import SwiftUI
import Combine
import QuartzCore

// MARK: - Guitar 101 page

struct Guitar101View: View {
    @Environment(AppState.self) var app
    @Environment(ProgressStore.self) var progress
    @State private var open: Lesson?

    var body: some View {
        Group {
            if let open {
                LessonPlayerView(lesson: open) { self.open = nil }
                    .id(open.id)
            } else {
                library
            }
        }
        .onAppear(perform: takePreset)
        .onChange(of: app.lessonPreset) { _, _ in takePreset() }
    }

    private func takePreset() {
        guard let id = app.lessonPreset else { return }
        app.lessonPreset = nil
        open = Lesson.named(id)
    }

    private var nextLesson: Lesson? { Lesson.all.first { progress.data.lessons[$0.id] == nil } }

    private var library: some View {
        let done = Lesson.all.filter { progress.data.lessons[$0.id] != nil }.count
        return Page {
            PageHeader(title: "Guitar 101", subtitle: "Short lessons that take you from never holding a guitar to playing your first songs.") {
                HStack(spacing: 10) {
                    Text("\(done) of \(Lesson.all.count) done").font(Theme.font(13, .semibold)).foregroundStyle(Theme.textDim)
                    ProgressView(value: Double(done), total: Double(Lesson.all.count)).frame(width: 120).tint(Theme.accent)
                }
            }
            if let next = nextLesson {
                HStack(spacing: 20) {
                    IconTile(icon: next.icon, tint: Theme.accent, size: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(done == 0 ? "Start here" : "Up next").font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.accent)
                        Text(next.title).font(Theme.font(24, .bold)).foregroundStyle(Theme.text)
                        Text(next.summary).font(Theme.font(14)).foregroundStyle(Theme.textDim)
                    }
                    Spacer()
                    Button { open = next } label: { Label(done == 0 ? "Start lesson" : "Continue", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle(large: true))
                }
                .card(padding: 22, radius: 22)
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "All lessons", subtitle: "Each one is a few short steps. Steps with a mic listen for you to play.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                    ForEach(Array(Lesson.all.enumerated()), id: \.element.id) { i, l in
                        Button { open = l } label: { card(l, number: i + 1) }.buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 14) {
                Image(systemName: "map.fill").foregroundStyle(Theme.accent)
                Text("The lessons are part of the Brand New path on your Home page, mixed in with riffs, chords and songs to practise what you learn.")
                    .font(Theme.font(13)).foregroundStyle(Theme.textDim)
                Spacer()
                Button("Go to Home") { app.selection = .home }.buttonStyle(SecondaryButtonStyle())
            }
            .card(padding: 16, radius: 16)
        }
    }

    private func card(_ l: Lesson, number: Int) -> some View {
        let complete = progress.data.lessons[l.id] != nil
        let listens = l.pages.filter { $0.check != nil }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZStack {
                    Circle().fill(complete ? AnyShapeStyle(Theme.success) : AnyShapeStyle(Theme.surface3))
                    if complete { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white) }
                    else { Text("\(number)").font(Theme.font(12, .bold)).foregroundStyle(Theme.textDim) }
                }
                .frame(width: 28, height: 28)
                Spacer()
                Image(systemName: l.icon).foregroundStyle(Theme.textFaint)
            }
            Text(l.title).font(Theme.font(16, .semibold)).foregroundStyle(Theme.text)
            Text(l.summary).font(Theme.font(12.5)).foregroundStyle(Theme.textDim).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Pill(icon: "clock", text: "\(l.minutes) min")
                if listens > 0 { Pill(icon: "mic.fill", text: "\(listens) to play") }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(complete ? Theme.success.opacity(0.4) : Theme.stroke))
        .contentShape(Rectangle())
    }
}

// MARK: - Lesson player

struct LessonPlayerView: View {
    @Environment(AppState.self) var app
    @Environment(ProgressStore.self) var progress
    @Environment(AudioEngine.self) var audio
    var lesson: Lesson
    var onBack: () -> Void

    @State private var index = 0
    @State private var listener = LessonListener()
    @State private var sound = LessonSoundPlayer()
    @State private var micHeld = false
    @State private var finished = false

    private var page: LessonPage { lesson.pages[index] }
    private var isLast: Bool { index == lesson.pages.count - 1 }

    var body: some View {
        Page {
            HStack {
                Button(action: onBack) { Label("Guitar 101", systemImage: "chevron.left") }
                    .buttonStyle(.plain).font(Theme.font(13, .semibold)).foregroundStyle(Theme.textDim)
                Spacer()
                if page.check != nil { MicStatusView() }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(lesson.title).font(Theme.font(13, .semibold)).foregroundStyle(Theme.accent)
                HStack(spacing: 5) {
                    ForEach(lesson.pages.indices, id: \.self) { i in
                        Capsule().fill(i <= index ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.track))
                            .frame(height: 5)
                            .onTapGesture { go(to: i) }
                    }
                }
                Text("Step \(index + 1) of \(lesson.pages.count)").font(Theme.font(12, .medium)).foregroundStyle(Theme.textFaint)
            }

            if finished { finishedCard } else { pageCard }
        }
        .onAppear { begin() }
        .onDisappear { stopListening(); sound.stop() }
    }

    private var pageCard: some View {
        VStack(alignment: .leading, spacing: 24) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 32) {
                    if page.visual != .none {
                        LessonVisualView(visual: page.visual, lit: listener.lit)
                            .frame(width: 440)
                    }
                    // an ideal width, so the side-by-side layout is chosen whenever there's room for it
                    textColumn.frame(minWidth: 340, idealWidth: 380, maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 24) {
                    LessonVisualView(visual: page.visual, lit: listener.lit).frame(maxWidth: 520)
                    textColumn
                }
            }
            Divider().overlay(Theme.stroke)
            HStack {
                Button { go(to: index - 1) } label: { Label("Back", systemImage: "chevron.left") }
                    .buttonStyle(SecondaryButtonStyle(large: true))
                    .disabled(index == 0)
                Spacer()
                if page.check != nil && !listener.passed {
                    Button("Skip this step") { advance() }
                        .buttonStyle(.plain).font(Theme.font(13, .medium)).foregroundStyle(Theme.textDim)
                        .padding(.trailing, 8)
                }
                Button { advance() } label: {
                    Label(isLast ? "Finish lesson" : "Next", systemImage: isLast ? "checkmark" : "chevron.right")
                }
                .buttonStyle(PrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .card(padding: 28, radius: 24)
        .id(index)
    }

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(page.title).font(Theme.font(28, .bold)).foregroundStyle(Theme.text)
            Text(page.text).font(Theme.font(15.5)).foregroundStyle(Theme.text.opacity(0.85))
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if !page.tips.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(page.tips.enumerated()), id: \.offset) { i, t in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if page.numbered {
                                Text("\(i + 1).").font(Theme.font(13, .bold)).foregroundStyle(Theme.accent)
                            } else {
                                Image(systemName: "lightbulb.fill").font(.system(size: 11)).foregroundStyle(Theme.accent)
                            }
                            Text(t).font(Theme.font(13.5)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface2))
            }
            if let s = page.sound {
                Button { sound.play(s) } label: { Label("Hear it", systemImage: "speaker.wave.2.fill") }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if let c = page.check { checkPanel(c) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func checkPanel(_ c: LessonCheck) -> some View {
        let passed = listener.passed
        let step = listener.step
        let hold = listener.hold
        let blocked = audio.permission == .denied || audio.permission == .restricted
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(passed ? Theme.success.opacity(0.18) : Theme.accent.opacity(0.14))
                    Image(systemName: passed ? "checkmark" : (blocked ? "mic.slash.fill" : "ear.fill"))
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(passed ? Theme.success : Theme.accent)
                        .symbolEffect(.pulse, isActive: !passed && !blocked)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(passed ? "Got it!" : (blocked ? "The microphone is off" : "Your turn: \(instruction(c))"))
                        .font(Theme.font(15, .semibold)).foregroundStyle(passed ? Theme.success : Theme.text)
                    Text(passed ? "Nice playing. On to the next step." :
                            blocked ? "Allow the mic in System Settings, or skip this step." :
                            !audio.isListening ? "Waiting for the microphone. If macOS asks, click Allow." :
                            (listener.hint ?? listener.heard ?? "Listening…"))
                        .font(Theme.font(12.5)).foregroundStyle(Theme.textDim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !passed && !blocked { LevelMeter(level: audio.level).frame(width: 60) }
            }
            // labels come from this page's check (the listener can still hold the last page's for a moment)
            let labels = stepLabels(c)
            if labels.count > 1 {
                HStack(spacing: 6) {
                    ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                        Text(label)
                            .font(Theme.font(12, .bold))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .foregroundStyle(i < step || passed ? Theme.onAccent : (i == step ? Theme.text : Theme.textFaint))
                            .background(Capsule().fill(i < step || passed ? AnyShapeStyle(Theme.success) : AnyShapeStyle(Theme.fill)))
                            .overlay(Capsule().strokeBorder(i == step && !passed ? Theme.accent : .clear, lineWidth: 1.5))
                    }
                }
            }
            if case .inTune = c, !blocked {
                TuningNeedle(cents: passed ? 0 : listener.cents)
            } else if !passed && hold > 0 {
                ProgressView(value: hold).tint(Theme.accent)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(passed ? Theme.success.opacity(0.08) : Theme.surface2))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(passed ? Theme.success.opacity(0.5) : Theme.stroke))
        .animation(.easeOut(duration: 0.2), value: passed)
    }

    private func instruction(_ c: LessonCheck) -> String {
        switch c {
        case .anySound: return "pluck any string"
        case .notes(let n) where n.count == 1: return LessonListener.describe(n[0])
        case .notes: return "play each note in turn"
        case .chords(let ch) where ch.count == 1: return "strum \(ch[0])"
        case .chords: return "play each chord in turn"
        case .strums(let k): return "strum \(k) times"
        case .inTune(let s): return "tune the \(Theory.stringLabels[s]) string"
        }
    }

    private func stepLabels(_ c: LessonCheck) -> [String] {
        switch c {
        case .notes(let n): return n.map { Theory.stringNames[$0.string] + "\($0.fret)" }
        case .chords(let ch): return ch
        case .strums(let k): return (1...max(1, k)).map { "\($0)" }
        case .anySound, .inTune: return [""]
        }
    }

    private var finishedCard: some View {
        let next = progress.nextPathStep
        return VStack(spacing: 18) {
            IconTile(icon: "graduationcap.fill", tint: Theme.success, size: 76)
            Text("Lesson complete!").font(Theme.font(30, .bold)).foregroundStyle(Theme.text)
            Text("You finished \(lesson.title).").font(Theme.font(15)).foregroundStyle(Theme.textDim)
            if let next {
                VStack(spacing: 6) {
                    Text("Next on your path").font(Theme.font(12.5, .semibold)).foregroundStyle(Theme.accent)
                    Label(next.title, systemImage: next.icon).font(Theme.font(18, .semibold)).foregroundStyle(Theme.text)
                    Text(next.detail).font(Theme.font(13)).foregroundStyle(Theme.textDim)
                }
                .padding(.top, 6)
            }
            HStack(spacing: 12) {
                Button("Back to Guitar 101", action: onBack).buttonStyle(SecondaryButtonStyle(large: true))
                if let next {
                    Button { app.go(to: next) } label: { Label("Keep going", systemImage: "arrow.right") }
                        .buttonStyle(PrimaryButtonStyle(large: true))
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .card(padding: 28, radius: 24)
    }

    // MARK: flow

    private func begin() {
        index = 0
        finished = false
        listener.onPass = { GuitarSynth.shared.click(accent: true) }
        arm()
    }

    private func go(to i: Int) {
        guard lesson.pages.indices.contains(i) else { return }
        sound.stop()
        finished = false
        withAnimation(.easeOut(duration: 0.18)) { index = i }
        // start listening once the new page is on screen, not in the middle of the page change
        DispatchQueue.main.async { arm() }
    }

    private func advance() {
        if isLast {
            sound.stop()
            stopListening()
            progress.recordLesson(lesson)
            withAnimation(.easeOut(duration: 0.2)) { finished = true }
        } else {
            go(to: index + 1)
        }
    }

    /// Start listening for this page's check, or stop the mic when it has none.
    private func arm() {
        if let c = page.check {
            if !micHeld { audio.acquire(); micHeld = true }
            listener.start(c, strictness: .relaxed)
        } else {
            stopListening()
        }
    }

    private func stopListening() {
        listener.stop()
        if micHeld { audio.release(); micHeld = false }
    }
}

extension AppState {
    /// Open whatever a learning-path step points at.
    func go(to step: PathStep) {
        switch step.kind {
        case .chords(let c): practice(chords: c)
        case .song(let t): if let s = SongCatalog.songs.first(where: { $0.title == t }) { openSong(s) }
        case .strum(let id): strumPreset = id; selection = .strum
        case .tune: selection = .tuner
        case .lesson(let id): lessonPreset = id; selection = .lessons
        case .riff(let id): riffPreset = id; selection = .riffs
        case .changes(let a, let b, _): changesPreset = (a, b); selection = .changes
        }
    }
}

// MARK: - Listening

/// Listens for what a lesson page asks the player to do.
@Observable
final class LessonListener {
    private(set) var passed = false
    private(set) var step = 0
    private(set) var total = 1
    private(set) var hold: Double = 0
    private(set) var heard: String?
    /// How far the string being tuned is from its note, in cents (nil while it's quiet).
    private(set) var cents: Double?
    /// Tuning advice for an in-tune check.
    private(set) var tuneHint: String?
    var hint: String? { tuneHint ?? chords.hint }
    /// The spot the player should play now, lit on the neck.
    private(set) var lit: FretSpot?
    @ObservationIgnored var onPass: (() -> Void)?

    @ObservationIgnored private var check: LessonCheck?
    @ObservationIgnored private var bag = Set<AnyCancellable>()
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var onsetSinceStep = false
    @ObservationIgnored private var lastHeardAt = 0.0
    @ObservationIgnored private let chords = ChordListener()

    static func describe(_ s: FretSpot) -> String {
        let name = Theory.stringLabels[s.string]
        return s.fret == 0 ? "the open \(name) string" : "\(name) string, fret \(s.fret)"
    }

    func start(_ c: LessonCheck, strictness: Strictness) {
        stop()
        check = c
        frames = 0; onsetSinceStep = false
        if passed { passed = false }
        if step != 0 { step = 0 }
        if hold != 0 { hold = 0 }
        if heard != nil { heard = nil }
        if cents != nil { cents = nil }
        if tuneHint != nil { tuneHint = nil }
        let count: Int
        switch c {
        case .anySound, .inTune: count = 1
        case .notes(let n): count = n.count
        case .chords(let ch): count = ch.count
        case .strums(let k): count = k
        }
        if total != count { total = count }
        updateLit()
        let engine = AudioEngine.shared
        engine.frames.receive(on: RunLoop.main).sink { [weak self] f in self?.frame(f) }.store(in: &bag)
        engine.onsets.receive(on: RunLoop.main).sink { [weak self] _ in self?.onset() }.store(in: &bag)
        if case .chords(let ch) = c {
            chords.strictness = strictness
            chords.reset()
            chords.target = ch.first
            chords.onHit = { [weak self] in self?.next() }
            chords.start()
        }
    }

    func stop() {
        bag.removeAll()
        chords.stop()
        if chords.target != nil { chords.target = nil }
        check = nil
        if lit != nil { lit = nil }
    }

    private func updateLit() {
        if case .notes(let n) = check, n.indices.contains(step) { lit = n[step] } else { lit = nil }
    }

    private func next() {
        guard !passed else { return }
        step += 1
        frames = 0; hold = 0; onsetSinceStep = false
        if step >= total {
            passed = true
            lit = nil
            chords.stop()
            onPass?()
        } else {
            if case .chords(let ch) = check { chords.target = ch[step] }
            updateLit()
        }
    }

    private func setHold(_ v: Double) { if hold != v { hold = v } }

    private func onset() {
        guard !passed else { return }
        onsetSinceStep = true
        if case .strums = check { next() }
    }

    private func frame(_ f: AnalysisFrame) {
        guard !passed, let check else { return }
        if case .inTune = check {} else if f.hasSound, let hz = f.f0 {
            let m = Int(Theory.midi(frequency: hz).rounded())
            let now = CACurrentMediaTime()
            if now - lastHeardAt > 0.25 {
                lastHeardAt = now
                let name = Theory.name(m % 12)
                if let open = Theory.openStrings.firstIndex(of: m) {
                    heard = "I hear \(name), the open \(Theory.stringLabels[open]) string."
                } else {
                    heard = "I hear \(name)."
                }
            }
        }
        switch check {
        case .anySound:
            frames = f.hasSound ? frames + 1 : max(0, frames - 1)
            setHold(min(1, Double(frames) / 4))
            if frames >= 4 { next() }
        case .notes(let n):
            guard n.indices.contains(step) else { return }
            // after the first note, wait for a fresh pluck, so a note still ringing can't pass the next one
            let fresh = step == 0 || onsetSinceStep
            let ok = fresh && NoteMatcher.evaluate(n[step].midi, frame: f)
            frames = ok ? frames + 1 : max(0, frames - 1)
            setHold(min(1, Double(frames) / 3))
            if frames >= 3 { next() }
        case .chords:
            setHold(chords.holdProgress)
        case .strums:
            break
        case .inTune(let s):
            tune(string: s, f)
        }
    }

    /// Tuning one open string: steer the player up or down until it holds within a few cents.
    private func tune(string s: Int, _ f: AnalysisFrame) {
        guard f.hasSound, let hz = AudioEngine.shared.pitch, hz > 50, hz < 1400 else {
            if cents != nil { cents = nil }
            frames = max(0, frames - 1)
            setHold(min(1, Double(frames) / 10))
            return
        }
        let target = Double(Theory.openStrings[s])
        let c = (Theory.midi(frequency: hz) - target) * 100
        let name = Theory.stringLabels[s]
        let hintText: String
        if abs(c) > 350 {
            hintText = c > 0 ? "That's much higher than the \(name) string. Check you're plucking the right string."
                             : "That's far too low. Make sure it's the \(name) string, then slowly tighten its peg."
        } else if abs(c) <= 6 {
            hintText = "In tune! Keep it ringing…"
        } else if c < 0 {
            hintText = abs(c) > 40 ? "Too low. Tighten the peg slowly while the string rings." : "A little low. Tighten it a tiny bit."
        } else {
            hintText = abs(c) > 40 ? "Too high. Loosen the peg a little, then tune back up to the note." : "A little high. Loosen it a tiny bit."
        }
        if tuneHint != hintText { tuneHint = hintText }
        let shown = max(-50, min(50, c))
        if cents != shown { cents = shown }
        frames = abs(c) <= 6 ? frames + 1 : max(0, frames - 2)
        setHold(min(1, Double(frames) / 10))
        if frames >= 10 { tuneHint = nil; next() }
    }
}

// MARK: - Sound

/// Plays a lesson page's example, and stops it when the page changes.
final class LessonSoundPlayer {
    private var generation = 0

    func stop() { generation += 1 }

    func play(_ s: LessonSound) {
        generation += 1
        let gen = generation
        let synth = GuitarSynth.shared
        func later(_ t: Double, _ f: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                guard let self, self.generation == gen else { return }
                f()
            }
        }
        switch s {
        case .note(let spot):
            synth.pluck(midi: spot.midi)
        case .chord(let name):
            if let shape = ChordLibrary.shape(for: name) { synth.strum(shape) }
        case .tab(let tab, let bpm):
            let beat = 60 / Double(bpm)
            for n in Riff.parse(tab, unit: 1) {
                for f in n.frets { later(n.start * beat) { synth.pluck(midi: Theory.openStrings[f.string] + f.fret, seconds: max(0.6, n.beats * beat * 1.4)) } }
            }
        case .strum(let chord, let pid):
            guard let shape = ChordLibrary.shape(for: chord),
                  let p = StrumPattern.library.first(where: { $0.id == pid }) else { return }
            let slot = 60 / 80.0 / Double(p.slotsPerBeat)
            let strokes = p.strokes
            for bar in 0..<2 {
                for (i, st) in strokes.enumerated() where st.isStrum {
                    let t = Double(bar * strokes.count + i) * slot
                    later(t) { synth.strum(shape, stroke: st, ring: 1.2, velocity: i % p.slotsPerBeat == 0 ? 0.9 : 0.7) }
                }
            }
        }
    }
}

// MARK: - Visuals

struct LessonVisualView: View {
    var visual: LessonVisual
    var lit: FretSpot? = nil

    var body: some View {
        Group {
            switch visual {
            case .none:
                EmptyView()
            case .symbol(let name):
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.12))
                    Image(systemName: name).font(.system(size: 84, weight: .semibold)).foregroundStyle(Theme.accent)
                }
                .frame(width: 210, height: 210)
                .frame(maxWidth: .infinity)
            case .guitar(let part):
                GuitarPartsView(highlight: part).frame(height: 230)
            case .neck(let spots, let highlight):
                NeckView(spots: spots, highlight: lit?.string ?? highlight, lit: lit).frame(height: 230)
            case .fingers:
                FingerNumbersView().frame(height: 260)
            case .chord(let name):
                chordBlock(name)
            case .chordPair(let a, let b):
                HStack(spacing: 18) {
                    chordBlock(a, width: 150)
                    Image(systemName: "arrow.right").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.textFaint)
                    chordBlock(b, width: 150)
                }
                .frame(maxWidth: .infinity)
            case .tab(let tab):
                TabStaff(tab: tab).frame(height: 190)
            case .strum(let id):
                if let p = StrumPattern.library.first(where: { $0.id == id }) {
                    VStack(spacing: 14) {
                        StrumPatternView(pattern: p, slotWidth: 44)
                        Text(p.tip).font(Theme.font(12.5)).foregroundStyle(Theme.textDim).multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(visual == .none ? 0 : 18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(visual == .none ? Color.clear : Theme.surface2))
    }

    private func chordBlock(_ name: String, width: CGFloat = 190) -> some View {
        VStack(spacing: 8) {
            Text(name).font(Theme.font(26, .heavy)).foregroundStyle(Theme.text)
            if let shape = ChordLibrary.shape(for: name) {
                ChordDiagramView(shape: shape, width: width)
                HStack {
                    Text(ChordDiagramView.leftHanded ? "thin" : "thick")
                    Spacer()
                    Text("strings").foregroundStyle(Theme.textFaint)
                    Spacer()
                    Text(ChordDiagramView.leftHanded ? "thick" : "thin")
                }
                .font(Theme.font(11, .medium)).foregroundStyle(Theme.textDim)
                .frame(width: width)
            }
        }
    }
}

/// A side view of a guitar with its parts labelled.
struct GuitarPartsView: View {
    var highlight: GuitarPart?

    var body: some View {
        let ink = Theme.text, dim = Theme.textDim, accent = Theme.accent
        let wood = Theme.text.opacity(0.10), wood2 = Theme.text.opacity(0.18)
        let hl = highlight
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cy = h * 0.48
            // body: lower and upper bouts
            let bodyX = w * 0.56
            let lower = CGRect(x: bodyX + w * 0.10, y: cy - h * 0.36, width: w * 0.32, height: h * 0.72)
            let upper = CGRect(x: bodyX - w * 0.02, y: cy - h * 0.28, width: w * 0.24, height: h * 0.56)
            let body = Path(ellipseIn: lower).union(Path(ellipseIn: upper))
            ctx.fill(body, with: .color(hl == .body ? accent.opacity(0.35) : wood))
            ctx.stroke(body, with: .color(hl == .body ? accent : wood2), lineWidth: 2)
            // sound hole
            let hole = CGRect(x: bodyX + w * 0.11, y: cy - h * 0.09, width: h * 0.18, height: h * 0.18)
            ctx.fill(Path(ellipseIn: hole), with: .color(hl == .soundhole ? accent : ink.opacity(0.55)))
            // bridge
            let bridge = CGRect(x: bodyX + w * 0.29, y: cy - h * 0.10, width: w * 0.025, height: h * 0.20)
            ctx.fill(Path(roundedRect: bridge, cornerRadius: 3), with: .color(hl == .bridge ? accent : ink.opacity(0.6)))
            // neck
            let neckL = w * 0.16, neckR = bodyX + w * 0.06
            let neck = CGRect(x: neckL, y: cy - h * 0.065, width: neckR - neckL, height: h * 0.13)
            ctx.fill(Path(neck), with: .color(hl == .neck ? accent.opacity(0.35) : wood2))
            // frets and inlay dots
            let fretCount = 12
            let scale = (neckR - neckL) * 1.65
            func fretX(_ n: Int) -> CGFloat { neckL + scale * (1 - pow(2, -CGFloat(n) / 12)) }
            for n in 1...fretCount {
                let x = fretX(n)
                ctx.stroke(Path { p in p.move(to: .init(x: x, y: neck.minY)); p.addLine(to: .init(x: x, y: neck.maxY)) },
                           with: .color(hl == .frets ? accent : ink.opacity(0.35)), lineWidth: hl == .frets ? 2 : 1.2)
            }
            for n in [3, 5, 7, 9, 12] {
                let x = (fretX(n - 1) + fretX(n)) / 2
                for dy in n == 12 ? [-h * 0.035, h * 0.035] : [0] {
                    ctx.fill(Path(ellipseIn: .init(x: x - 3, y: cy + dy - 3, width: 6, height: 6)), with: .color(ink.opacity(0.3)))
                }
            }
            if hl == .frets {
                for n in 1...3 {
                    let x = (fretX(n - 1) + fretX(n)) / 2
                    ctx.draw(Text("\(n)").font(.system(size: 12, weight: .heavy)).foregroundColor(accent), at: .init(x: x, y: neck.minY - 10))
                }
            }
            // nut
            ctx.fill(Path(CGRect(x: neckL - 3, y: neck.minY, width: 5, height: neck.height)), with: .color(hl == .nut ? accent : ink.opacity(0.8)))
            // headstock and pegs
            let head = CGRect(x: w * 0.03, y: cy - h * 0.10, width: neckL - w * 0.03 - 3, height: h * 0.20)
            ctx.fill(Path(roundedRect: head, cornerRadius: 8), with: .color(hl == .headstock ? accent.opacity(0.35) : wood2))
            for i in 0..<3 {
                let x = head.minX + head.width * (0.22 + CGFloat(i) * 0.28)
                for side in [-1.0, 1.0] {
                    let y = side < 0 ? head.minY - 9 : head.maxY + 1
                    ctx.fill(Path(roundedRect: .init(x: x - 4, y: y, width: 8, height: 8), cornerRadius: 2), with: .color(hl == .pegs ? accent : ink.opacity(0.5)))
                }
            }
            // strings
            for s in 0..<6 {
                let y = neck.minY + neck.height * (0.12 + CGFloat(s) * 0.152)
                ctx.stroke(Path { p in p.move(to: .init(x: head.minX + head.width * 0.15, y: y)); p.addLine(to: .init(x: bridge.midX, y: y)) },
                           with: .color(ink.opacity(0.55)), lineWidth: 0.6 + CGFloat(s) * 0.25)
            }
            // labels
            func label(_ p: GuitarPart, _ at: CGPoint, _ to: CGPoint) {
                let on = hl == p
                let c: Color = on ? accent : dim
                ctx.stroke(Path { q in q.move(to: at); q.addLine(to: to) }, with: .color(c.opacity(on ? 1 : 0.5)), lineWidth: 1)
                ctx.draw(Text(p.title).font(.system(size: on ? 13 : 11.5, weight: on ? .bold : .medium)).foregroundColor(c),
                         at: at, anchor: at.y < cy ? .bottom : .top)
            }
            let top: CGFloat = 16, bottom = h - 16
            label(.pegs, .init(x: head.midX, y: top), .init(x: head.midX, y: head.minY - 10))
            label(.headstock, .init(x: head.midX - 8, y: bottom), .init(x: head.midX - 8, y: head.maxY + 10))
            label(.nut, .init(x: neckL, y: bottom - 26), .init(x: neckL, y: neck.maxY + 2))
            label(.frets, .init(x: fretX(4), y: top + 22), .init(x: fretX(4), y: neck.minY - 2))
            label(.neck, .init(x: fretX(9), y: bottom - 26), .init(x: fretX(9), y: neck.maxY + 2))
            label(.soundhole, .init(x: hole.midX, y: top), .init(x: hole.midX, y: hole.minY))
            label(.bridge, .init(x: bridge.midX + 10, y: bottom), .init(x: bridge.midX, y: bridge.maxY))
            label(.body, .init(x: lower.maxX - w * 0.04, y: top + 22), .init(x: lower.maxX - w * 0.06, y: lower.minY + h * 0.12))
        }
        .accessibilityLabel("A guitar with its parts labelled: headstock, tuning pegs, nut, neck, frets, body, sound hole and bridge.")
    }
}

/// The neck seen face-on, laid out like TAB: high e at the top, low E at the bottom, nut on the left.
struct NeckView: View {
    var spots: [FretSpot]
    var highlight: Int?
    var lit: FretSpot?
    var frets = 5

    var body: some View {
        let ink = Theme.text, accent = Theme.accent, onAccent = Theme.onAccent, dim = Theme.textDim
        let wood = Theme.text.opacity(0.07)
        let spots = spots, highlight = highlight, lit = lit, frets = frets
        Canvas { ctx, size in
            let left: CGFloat = 78, right: CGFloat = 16, top: CGFloat = 16, bottom: CGFloat = 30
            let gw = size.width - left - right, gh = size.height - top - bottom
            let fw = gw / CGFloat(frets), sg = gh / 5
            func y(_ s: Int) -> CGFloat { top + CGFloat(5 - s) * sg }
            func x(_ f: Int) -> CGFloat { f == 0 ? left - 22 : left + (CGFloat(f) - 0.5) * fw }
            ctx.fill(Path(CGRect(x: left, y: top - 8, width: gw, height: gh + 16)), with: .color(wood))
            for f in 1...frets {
                let fx = left + CGFloat(f) * fw
                ctx.stroke(Path { p in p.move(to: .init(x: fx, y: top - 8)); p.addLine(to: .init(x: fx, y: top + gh + 8)) }, with: .color(ink.opacity(0.28)), lineWidth: 1.5)
                ctx.draw(Text("\(f)").font(.system(size: 11, weight: .semibold)).foregroundColor(dim), at: .init(x: left + (CGFloat(f) - 0.5) * fw, y: size.height - 10))
            }
            if frets >= 3 { ctx.fill(Path(ellipseIn: .init(x: left + 2.5 * fw - 4, y: top + gh / 2 - 4, width: 8, height: 8)), with: .color(ink.opacity(0.18))) }
            if frets >= 5 { ctx.fill(Path(ellipseIn: .init(x: left + 4.5 * fw - 4, y: top + gh / 2 - 4, width: 8, height: 8)), with: .color(ink.opacity(0.18))) }
            ctx.fill(Path(CGRect(x: left - 3, y: top - 8, width: 6, height: gh + 16)), with: .color(ink.opacity(0.85)))
            for s in 0..<6 {
                let on = highlight == s
                ctx.stroke(Path { p in p.move(to: .init(x: left - 40, y: y(s))); p.addLine(to: .init(x: left + gw, y: y(s))) },
                           with: .color(on ? accent : ink.opacity(0.55)), lineWidth: (on ? 1.5 : 0.8) + CGFloat(5 - s) * 0.35)
                let label = ["E", "A", "D", "G", "B", "e"][s]
                ctx.draw(Text(label).font(.system(size: on ? 15 : 13, weight: .bold)).foregroundColor(on ? accent : ink), at: .init(x: 14, y: y(s)))
                ctx.draw(Text("\(6 - s)").font(.system(size: 10, weight: .medium)).foregroundColor(dim), at: .init(x: 30, y: y(s)))
            }
            var all = spots
            if let lit, !all.contains(where: { $0.string == lit.string && $0.fret == lit.fret }) { all.append(lit) }
            for sp in all {
                let isLit = lit.map { $0.string == sp.string && $0.fret == sp.fret } ?? false
                let c = CGPoint(x: x(sp.fret), y: y(sp.string))
                let r: CGFloat = sp.fret == 0 ? 9 : 13
                let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                if sp.fret == 0 {
                    ctx.stroke(Path(ellipseIn: rect), with: .color(isLit || spots.count == 1 ? accent : ink.opacity(0.6)), lineWidth: 2.5)
                } else {
                    ctx.fill(Path(ellipseIn: rect), with: .color(accent))
                    if let fg = sp.finger {
                        ctx.draw(Text("\(fg)").font(.system(size: 13, weight: .heavy)).foregroundColor(onAccent), at: c)
                    }
                }
                if isLit {
                    ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)), with: .color(accent.opacity(0.5)), lineWidth: 2)
                }
            }
        }
        .accessibilityLabel("Guitar neck, high e string at the top and low E at the bottom, frets 1 to \(frets).")
    }
}

/// A fretting hand with each finger's number.
struct FingerNumbersView: View {
    var body: some View {
        let accent = Theme.accent, onAccent = Theme.onAccent, skin = Theme.text.opacity(0.12), ink = Theme.text, dim = Theme.textDim
        Canvas { ctx, size in
            let cx = size.width / 2
            let palm = CGRect(x: cx - 78, y: size.height * 0.50, width: 156, height: size.height * 0.42)
            ctx.fill(Path(roundedRect: palm, cornerRadius: 40), with: .color(skin))
            let fingers: [(dx: CGFloat, len: CGFloat, n: String, name: String)] = [
                (-57, 0.38, "1", "Index"), (-19, 0.45, "2", "Middle"), (19, 0.41, "3", "Ring"), (57, 0.30, "4", "Little")]
            for f in fingers {
                let fw: CGFloat = 34
                let rect = CGRect(x: cx + f.dx - fw / 2, y: palm.minY - size.height * f.len + 20, width: fw, height: size.height * f.len + 10)
                ctx.fill(Path(roundedRect: rect, cornerRadius: fw / 2), with: .color(skin))
                let tip = CGPoint(x: rect.midX, y: rect.minY + fw / 2)
                ctx.fill(Path(ellipseIn: .init(x: tip.x - 14, y: tip.y - 14, width: 28, height: 28)), with: .color(accent))
                ctx.draw(Text(f.n).font(.system(size: 16, weight: .heavy)).foregroundColor(onAccent), at: tip)
                ctx.draw(Text(f.name).font(.system(size: 11, weight: .medium)).foregroundColor(dim), at: .init(x: tip.x, y: tip.y - 26))
            }
            // thumb, off to the side
            var thumb = Path(roundedRect: .init(x: -17, y: -48, width: 34, height: 96), cornerRadius: 17)
            thumb = thumb.applying(CGAffineTransform(rotationAngle: -0.85)).applying(CGAffineTransform(translationX: palm.minX - 6, y: palm.midY + 4))
            ctx.fill(thumb, with: .color(skin))
            let tt = CGPoint(x: palm.minX - 36, y: palm.midY - 28)
            ctx.fill(Path(ellipseIn: .init(x: tt.x - 14, y: tt.y - 14, width: 28, height: 28)), with: .color(ink.opacity(0.55)))
            ctx.draw(Text("T").font(.system(size: 15, weight: .heavy)).foregroundColor(Theme.surface), at: tt)
            ctx.draw(Text("Thumb").font(.system(size: 11, weight: .medium)).foregroundColor(dim), at: .init(x: tt.x - 4, y: tt.y + 26))
        }
        .accessibilityLabel("Fretting hand: index is 1, middle 2, ring 3, little finger 4, thumb T.")
    }
}

/// TAB from the riff shorthand: six lines with fret numbers on them.
struct TabStaff: View {
    var tab: String

    var body: some View {
        let notes = Riff.parse(tab, unit: 1)
        let ink = Theme.text, accent = Theme.accent, dim = Theme.textDim, bg = Theme.surface2
        Canvas { ctx, size in
            let left: CGFloat = 34, right: CGFloat = 14, top: CGFloat = 16
            let gap = (size.height - top * 2) / 5
            func y(_ s: Int) -> CGFloat { top + CGFloat(5 - s) * gap }
            for s in 0..<6 {
                ctx.stroke(Path { p in p.move(to: .init(x: left, y: y(s))); p.addLine(to: .init(x: size.width - right, y: y(s))) },
                           with: .color(ink.opacity(0.35)), lineWidth: 1)
                ctx.draw(Text(Theory.stringNames[s]).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(dim),
                         at: .init(x: 14, y: y(s)))
            }
            ctx.stroke(Path { p in p.move(to: .init(x: left, y: y(5))); p.addLine(to: .init(x: left, y: y(0))) }, with: .color(ink.opacity(0.5)), lineWidth: 2)
            guard let end = notes.last?.end, end > 0 else { return }
            let span = size.width - left - right - 30
            for n in notes {
                let x = left + 22 + CGFloat(n.start / end) * span
                for f in n.frets {
                    let p = CGPoint(x: x, y: y(f.string))
                    ctx.fill(Path(CGRect(x: p.x - 10, y: p.y - 9, width: 20, height: 18)), with: .color(bg))
                    ctx.draw(Text("\(f.fret)").font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundColor(accent), at: p)
                }
            }
        }
        .accessibilityLabel("TAB: six lines, high e at the top and low E at the bottom, with fret numbers to play.")
    }
}

/// A simple tuning meter: the dot sits in the middle when the string is in tune.
struct TuningNeedle: View {
    var cents: Double?

    var body: some View {
        let c = cents ?? 0
        let active = cents != nil
        let good = active && abs(c) <= 6
        let tint: Color = !active ? Theme.textFaint : (good ? Theme.success : (abs(c) < 20 ? Theme.warn : Theme.danger))
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track).frame(height: 8)
                    Capsule().fill(Theme.success.opacity(0.35)).frame(width: w * 0.12, height: 8).offset(x: w * 0.44)
                    Rectangle().fill(Theme.textDim).frame(width: 2, height: 22).offset(x: w / 2 - 1)
                    Circle().fill(tint).frame(width: 20, height: 20)
                        .offset(x: (w - 20) * CGFloat((c + 50) / 100))
                        .opacity(active ? 1 : 0.3)
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: c)
                }
                .frame(height: 22)
            }
            .frame(height: 22)
            HStack {
                Text("too low · tighten").font(Theme.font(11, .medium)).foregroundStyle(Theme.textFaint)
                Spacer()
                Text(active ? String(format: "%+d cents", Int(c.rounded())) : "pluck the string").font(Theme.font(11, .semibold)).foregroundStyle(tint).monospacedDigit()
                Spacer()
                Text("loosen · too high").font(Theme.font(11, .medium)).foregroundStyle(Theme.textFaint)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(active ? (good ? "In tune" : (c < 0 ? "Too low by \(Int(-c)) cents" : "Too high by \(Int(c)) cents")) : "Waiting for the string")
    }
}
