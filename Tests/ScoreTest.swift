// Melody, lyrics and chords from a song's vocal transcription (`VocalScores`).
//   build/selftest --score                     every song below: what was found and how well it fits
//   build/selftest --score "let it be"         one song, printed as a chord sheet over its lyrics
#if SELFTEST
import Foundation
import AVFoundation

extension SelfTest {
    static let scoreSongs: [(String, String)] = [
        ("Let It Be", "The Beatles"), ("Knockin' on Heaven's Door", "Bob Dylan"), ("Brown Eyed Girl", "Van Morrison"),
        ("I'm Yours", "Jason Mraz"), ("Creep", "Radiohead"), ("A Horse with No Name", "America"),
        ("Wonderwall", "Oasis"), ("Hallelujah", "Jeff Buckley"), ("Hey Jude", "The Beatles"),
        ("Perfect", "Ed Sheeran"), ("Stand by Me", "Ben E. King"), ("Riptide", "Vance Joy"),
        ("Wish You Were Here", "Pink Floyd"), ("Imagine", "John Lennon"), ("Let Her Go", "Passenger"),
        ("Hotel California", "Eagles"), ("Zombie", "The Cranberries"), ("Country Roads", "John Denver"),
        ("Free Fallin'", "Tom Petty"), ("Sweet Home Alabama", "Lynyrd Skynyrd"),
    ]

    static func scoreChecks() {
        let args = CommandLine.arguments
        let one = args.firstIndex(of: "--score").flatMap { args.count > $0 + 1 && !args[$0 + 1].hasPrefix("--") ? args[$0 + 1] : nil }
        let songs = one.map { q in scoreSongs.filter { $0.0.lowercased().contains(q.lowercased()) } } ?? scoreSongs
        var built = 0, linesTotal = 0, linesMatched = 0, syllablesShort = 0
        for (title, artist) in songs {
            guard let chart = sync({ await ChordCharts.find(title: title, artist: artist) }) else {
                print("   \(title) — \(artist): no chord chart"); continue
            }
            guard let score = sync({ await VocalScores.fetch(songId: chart.songId) }) else {
                print("   \(title) — \(artist): chart, but no vocal track with lyrics"); continue
            }
            let onsets = score.notes.filter { n in score.notes.first.map { _ in true } ?? false && n.beats > 0 }.count
            let lyricFrom = score.syllables.first?.note ?? 0
            let leftover = onsets - lyricFrom - score.syllables.count
            guard let b = VocalScores.build(score, chart: chart, chartShift: chart.capo, tabChords: ProcessInfo.processInfo.environment["SCORE_CHART"] != "1") else {
                let t = VocalScores.time(chart, on: score) { ChordCharts.playable($0) }
                print("   \(title) — \(artist): couldn't fit the chart to the tab (lines \(t.linesMatched)/\(t.lines), chords \(t.chords.count))")
                continue
            }
            built += 1
            linesTotal += b.timing.lines; linesMatched += b.timing.linesMatched
            if leftover < 0 { syllablesShort += 1 }
            let shift = VocalScores.melodyShift(score, chords: b.timing.chords).shift
            print(String(format: "   %@ — %@: %d notes, %d syllables (%d notes after the lyrics), %d lines (%d on a chart line), %d/%d chords on a sung word, melody on chord tones %.0f%% (shift %+d), %d BPM, %d/4",
                         title, artist, score.notes.count, score.syllables.count, leftover, b.timing.lines, b.timing.linesMatched,
                         b.timing.anchored, b.timing.placed, 100 * b.melodyFit, shift, b.bpm, b.beatsPerBar))
            if one != nil { printSheet(b) }
        }
        print("\nVocal transcriptions: \(built) of \(songs.count) songs built · \(linesMatched)/\(linesTotal) sung lines found in the chord chart")
    }

    /// The built song as a chord sheet: each chord over the syllable it changes on.
    static func printSheet(_ b: VocalScores.Built) {
        // chord changes on the song's timeline
        var changes: [(Double, String)] = []
        var beat = 0.0
        for sec in b.sections {
            print("\n[\(sec.name)] \(sec.chords)")
            for t in sec.tokens(beatsPerBar: b.beatsPerBar) {
                if changes.last?.1 != t.chord { changes.append((beat, t.chord)) }
                beat += t.beats
            }
        }
        print("")
        var lastLineEnd = -1.0
        for line in b.lyrics {
            guard let parts = line.parts else { continue }
            // chords between lines
            let gap = changes.filter { $0.0 > lastLineEnd + 0.01 && $0.0 < line.start - 0.01 }
            if !gap.isEmpty { print("   | " + gap.map(\.1).joined(separator: " ") + " |") }
            var top = "", bottom = ""
            for (k, p) in parts.enumerated() {
                let next = k + 1 < parts.count ? parts[k + 1].start : line.end
                let here = changes.filter { $0.0 >= (k == 0 ? min(p.start, line.start) - 0.01 : p.start - 0.01) && $0.0 < next - 0.01 }
                let label = here.map(\.1).joined(separator: " ")
                let width = max(p.text.count, label.isEmpty ? 0 : label.count + 1)
                top += label.padding(toLength: width, withPad: " ", startingAt: 0)
                bottom += p.text.padding(toLength: width, withPad: p.text.hasSuffix(" ") ? " " : "-", startingAt: 0)
            }
            print(top.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression))
            print(bottom)
            lastLineEnd = line.end
        }
    }

    /// The Add Song path on the bench previews (build/bench): chart, vocal transcription, song. Checks the
    /// transcribed tune is in the recording's key by comparing its notes with the notes heard in the preview.
    static func scoreBench() {
        let dir = URL(fileURLWithPath: "build/bench")
        let slugs = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".track.json") }.map { String($0.dropLast(".track.json".count)) }.sorted()
        var built = 0, keyRight = 0, fromTab = 0
        for slug in slugs {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(slug + ".track.json")),
                  let t = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let title = t["trackName"] as? String, let artist = t["artistName"] as? String,
                  let tr = try? Transcriber.analyze(url: dir.appendingPathComponent(slug + ".m4a")) else { print("   \(slug): no preview"); continue }
            let seconds = (t["trackTimeMillis"] as? Double).map { $0 / 1000 }
            guard let chart = sync({ await ChordCharts.find(title: title, artist: artist) }) else { print("   \(title): no chart"); continue }
            guard let m = ChordCharts.match(chart, to: tr, trackSeconds: seconds), m.quality != .poor else {
                print("   \(title): chart doesn't fit the recording"); continue
            }
            guard let score = sync({ await VocalScores.fetch(songId: chart.songId) }) else { print("   \(title): no vocal transcription"); continue }
            guard let b = VocalScores.build(score, chart: chart, chartShift: m.shift, heard: tr.heardMelody, tabChords: ProcessInfo.processInfo.environment["SCORE_CHART"] != "1") else {
                print("   \(title): vocal transcription doesn't fit the chart"); continue
            }
            built += 1
            if b.timing.source == "tab" { fromTab += 1 }
            // the tune's notes against the notes heard in the preview, at every key shift
            func hist(_ ms: [(Int, Double)]) -> [Double] {
                var h = [Double](repeating: 0, count: 12)
                for (m, w) in ms { h[(m % 12 + 12) % 12] += w }
                let n = sqrt(h.reduce(0) { $0 + $1 * $1 })
                return h.map { $0 / max(1e-9, n) }
            }
            let heard = hist(tr.heardMelody.map { ($0.midi, $0.end - $0.start) })
            let tune = hist(b.melody.map { ($0.midi, $0.beats) })
            let fits = (0..<12).map { k in (0..<12).reduce(0.0) { $0 + tune[$1] * heard[($1 + k) % 12] } }
            let bestK = fits.indices.max { fits[$0] < fits[$1] }!
            if bestK == 0 { keyRight += 1 }
            print(String(format: "   %@ — %@: chords from the %@ · key from %@ · %d/%d lines with chords on their words · tune on chord tones %.0f%% · tune vs recording: same key %@ (%.2f vs next best %.2f) · %d notes, %d lines, %d BPM",
                         title, artist, b.timing.source, b.keyFromRecording ? "recording" : "chords", b.timing.linesMatched, b.timing.lines, 100 * b.melodyFit,
                         bestK == 0 ? "yes" : "NO, off by \(bestK)", fits[0], fits.enumerated().filter { $0.offset != 0 }.map(\.element).max() ?? 0,
                         b.melody.count, b.lyrics.count, b.bpm))
        }
        print("\nVocal transcriptions on the bench previews: \(built) of \(slugs.count) songs built (\(fromTab) with the tab's own chord names) · tune in the recording's key for \(keyRight) of \(built)")
    }

    /// The tune of one song rendered on the melody instrument to a WAV file, for listening.
    ///   build/selftest --score-render "let it be" build/listen/let-it-be-melody.wav
    static func scoreRender() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--score-render"), args.count > i + 2,
              let song = scoreSongs.first(where: { $0.0.lowercased().contains(args[i + 1].lowercased()) }),
              let chart = sync({ await ChordCharts.find(title: song.0, artist: song.1) }),
              let score = sync({ await VocalScores.fetch(songId: chart.songId) }),
              let b = VocalScores.build(score, chart: chart, chartShift: chart.capo, tabChords: ProcessInfo.processInfo.environment["SCORE_CHART"] != "1") else { print("couldn't build it"); return }
        let out = URL(fileURLWithPath: args[i + 2])
        try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sr = 44100.0
        let engine = AVAudioEngine(), sampler = AVAudioUnitSampler(), reverb = AVAudioUnitReverb()
        engine.attach(sampler); engine.attach(reverb)
        reverb.loadFactoryPreset(.mediumRoom); reverb.wetDryMix = 18
        let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 2)!
        engine.connect(sampler, to: reverb, format: fmt)
        engine.connect(reverb, to: engine.mainMixerNode, format: fmt)
        try? engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: 512)
        try? sampler.loadSoundBankInstrument(at: MelodyVoice.soundBank, program: 0, bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB), bankLSB: 0)
        try? engine.start()
        let beat = 60 / Double(b.bpm)
        let octave = MelodyVoice.octaveShift(b.melody)
        var cues: [(Int, Bool, UInt8)] = []
        for n in b.melody {
            let m = UInt8(n.midi + octave)
            let on = Int(n.start * beat * sr), off = Int((n.start * beat + max(0.08, n.beats * beat - min(0.06, n.beats * beat * 0.15))) * sr)
            cues.append((on, true, m)); cues.append((off, false, m))
        }
        cues.sort { $0.0 != $1.0 ? $0.0 < $1.0 : (!$0.1 && $1.1) }
        let total = (cues.last?.0 ?? 0) + Int(2 * sr)
        guard let file = try? AVAudioFile(forWriting: out, settings: fmt.settings),
              let buf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512) else { return }
        var k = 0
        while Int(engine.manualRenderingSampleTime) < total {
            let now = Int(engine.manualRenderingSampleTime)
            while k < cues.count && cues[k].0 <= now {
                if cues[k].1 { sampler.startNote(cues[k].2, withVelocity: 96, onChannel: 0) } else { sampler.stopNote(cues[k].2, onChannel: 0) }
                k += 1
            }
            let step = AVAudioFrameCount(min(512, max(1, (k < cues.count ? cues[k].0 : total) - now)))
            guard (try? engine.renderOffline(step, to: buf)) == .success else { break }
            try? file.write(from: buf)
        }
        print("Wrote \(out.path): \(b.melody.count) notes, \(b.bpm) BPM")
    }

    /// The vocal transcription lined up with each bench preview by chroma DTW (`ScoreSync`), checked
    /// against LRCLIB's line timings (placed in the preview by the sung words): when each sung line
    /// starts in the recording. Then each transcription against another song's preview, to see how
    /// well the fit tells the right recording from a wrong one.
    ///   build/selftest --sync-bench
    static func syncBench() {
        let dir = URL(fileURLWithPath: "build/bench")
        let slugs = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".track.json") }.map { String($0.dropLast(".track.json".count)) }.sorted()
        struct Case { var slug: String; var tr: Transcription; var built: VocalScores.Built }
        var cases: [Case] = []
        var errors: [Double] = []
        var rightFits: [Double] = []
        for slug in slugs {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(slug + ".track.json")),
                  let t = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let title = t["trackName"] as? String, let artist = t["artistName"] as? String else { continue }
            let audio = dir.appendingPathComponent(slug + ".m4a")
            guard let tr = try? Transcriber.analyze(url: audio) else { continue }
            let seconds = (t["trackTimeMillis"] as? Double).map { $0 / 1000 } ?? 240
            guard let chart = sync({ await ChordCharts.find(title: title, artist: artist) }),
                  let m = ChordCharts.match(chart, to: tr, trackSeconds: seconds), m.quality != .poor,
                  let score = sync({ await VocalScores.fetch(songId: chart.songId) }),
                  let b = VocalScores.build(score, chart: chart, chartShift: m.shift, heard: tr.heardMelody) else {
                print("   \(slug): no vocal transcription to line up"); continue
            }
            cases.append(Case(slug: slug, tr: tr, built: b))
            guard let map = ScoreSync.align(sections: b.sections, beatsPerBar: b.beatsPerBar, bpm: b.bpm, melody: b.melody, to: tr, partial: true) else {
                print("   \(slug): no alignment"); continue
            }
            rightFits.append(map.fit)
            // where the preview sits in the track, from the sung words against the timed lyrics
            var line = String(format: "   %@: fit %.2f, %.0f%% of the song", slug, map.fit, 100 * map.coverage)
            if let lrc = (try? String(contentsOf: dir.appendingPathComponent(slug + ".lrc"), encoding: .utf8)).map(Lyrics.parseLRC), !lrc.isEmpty {
                let words = sync { await WordListener.words(url: audio, language: WordListener.language(of: lrc)) }
                if let wa = Lyrics.alignWords(lrc, heard: words, recordingSeconds: tr.duration, range: 0...max(0, seconds - tr.duration)), wa.trustworthy {
                    var errs: [Double] = []
                    for l in b.lyrics {
                        guard let at = map.time(atBeat: l.start), at > 0.5, at < tr.duration - 1 else { continue }
                        let mine = VocalScores.norm(l.text)
                        // the timed line with the same words nearest to where we put it
                        let cands = lrc.filter { lcsRatio(VocalScores.norm($0.text), mine) >= 0.7 }
                        guard let best = cands.min(by: { abs($0.time - wa.offset - at) < abs($1.time - wa.offset - at) }) else { continue }
                        errs.append(at - (best.time - wa.offset))
                    }
                    if !errs.isEmpty {
                        let abs = errs.map { Swift.abs($0) }.sorted()
                        errors += abs
                        line += String(format: " · %d sung lines: median error %.2f s, within 0.5 s %d/%d", errs.count, abs[abs.count / 2],
                                       abs.filter { $0 <= 0.5 }.count, abs.count)
                    }
                } else { line += " · (preview not placed in the timed lyrics)" }
            }
            print(line)
        }
        // wrong recordings
        var wrongFits: [Double] = []
        for (k, c) in cases.enumerated() where cases.count > 1 {
            let other = cases[(k + 1) % cases.count]
            if let map = ScoreSync.align(sections: c.built.sections, beatsPerBar: c.built.beatsPerBar, bpm: c.built.bpm, melody: c.built.melody, to: other.tr, partial: true) {
                wrongFits.append(map.fit)
            }
        }
        let e = errors.sorted()
        func med(_ v: [Double]) -> Double { let s = v.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }
        print(String(format: "\nSync: %d sung lines checked · median error %.2f s · within 0.5 s %.0f%% · within 1 s %.0f%%",
                     e.count, med(e), 100 * Double(e.filter { $0 <= 0.5 }.count) / Double(max(1, e.count)), 100 * Double(e.filter { $0 <= 1 }.count) / Double(max(1, e.count))))
        print(String(format: "Fit: right recording %@ · wrong recording %@",
                     rightFits.sorted().map { String(format: "%.2f", $0) }.joined(separator: " "), wrongFits.sorted().map { String(format: "%.2f", $0) }.joined(separator: " ")))
    }

    /// Share of letters two normalised strings have in common, in order.
    static func lcsRatio(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var prev = [Int](repeating: 0, count: y.count + 1), cur = prev
        for i in 1...x.count {
            for j in 1...y.count { cur[j] = x[i - 1] == y[j - 1] ? prev[j - 1] + 1 : max(prev[j], cur[j - 1]) }
            prev = cur
        }
        return 2 * Double(prev[y.count]) / Double(x.count + y.count)
    }
}
#endif
