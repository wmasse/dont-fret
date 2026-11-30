import AVFoundation

/// Plays a song's tune on a clear, non-guitar instrument so it stands out from the strummed chords:
/// Apple's built-in General MIDI sounds (`gs_instruments.dls`, part of macOS) through a little reverb.
@MainActor
final class MelodyVoice {
    static let shared = MelodyVoice()

    enum Sound: Int, CaseIterable, Identifiable {
        case piano = 0, electricPiano = 4, vibraphone = 11, flute = 73
        var id: Int { rawValue }
        var name: String {
            switch self {
            case .piano: return "Piano"
            case .electricPiano: return "Electric Piano"
            case .vibraphone: return "Vibraphone"
            case .flute: return "Flute"
            }
        }
        static var chosen: Sound {
            get { Sound(rawValue: UserDefaults.standard.object(forKey: "melodySound") as? Int ?? 0) ?? .piano }
            set { UserDefaults.standard.set(newValue.rawValue, forKey: "melodySound") }
        }
    }

    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private let reverb = AVAudioUnitReverb()
    private var loaded: Sound?
    private var sounding: Set<UInt8> = []

    nonisolated static let soundBank = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")

    private init() {
        engine.attach(sampler)
        engine.attach(reverb)
        reverb.loadFactoryPreset(.mediumRoom)
        reverb.wetDryMix = 18
        // General MIDI sounds are mixed quietly; lift the tune so it sits over the guitar
        sampler.overallGain = 6
        engine.connect(sampler, to: reverb, format: nil)
        engine.connect(reverb, to: engine.mainMixerNode, format: nil)
    }

    /// Gets the instrument ready (loading takes a moment the first time).
    func prepare(_ sound: Sound = .chosen) {
        if !engine.isRunning { try? engine.start() }
        guard loaded != sound else { return }
        if FileManager.default.fileExists(atPath: Self.soundBank.path) {
            try? sampler.loadSoundBankInstrument(at: Self.soundBank, program: UInt8(sound.rawValue),
                                                 bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: UInt8(kAUSampler_DefaultBankLSB))
        }
        loaded = sound
    }

    var volume: Float {
        get { sampler.volume }
        set { sampler.volume = newValue }
    }

    func noteOn(_ midi: Int, velocity: UInt8 = 92) {
        let n = UInt8(max(0, min(127, midi)))
        if sounding.contains(n) { sampler.stopNote(n, onChannel: 0) }
        sampler.startNote(n, withVelocity: velocity, onChannel: 0)
        sounding.insert(n)
    }

    func noteOff(_ midi: Int) {
        let n = UInt8(max(0, min(127, midi)))
        sampler.stopNote(n, onChannel: 0)
        sounding.remove(n)
    }

    func silence() {
        for n in sounding { sampler.stopNote(n, onChannel: 0) }
        sounding.removeAll()
    }

    /// The octave to play a tune in so it sits clearly above the guitar: its middle note near the
    /// top of the treble staff's range (around A4).
    nonisolated static func octaveShift(_ melody: [MelodyNote]) -> Int {
        let sorted = melody.map(\.midi).sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted[sorted.count / 2]
        return Int(((69 - Double(middle)) / 12).rounded()) * 12
    }
}
