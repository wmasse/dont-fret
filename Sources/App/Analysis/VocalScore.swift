import Foundation

// The sung melody and its lyrics from a human-made transcription, with the chord chart's chords
// timed to the syllables they're written over.
//
// Picking a melody out of a full mix gets about 70% of the notes right (`--melody-bench`). Songsterr
// tabs usually include a vocal track that people have written out note by note, with the lyrics
// attached one syllable per note. From that we know the exact tune and exactly when every syllable
// is sung, on the song's own bars. A chord chart says which syllable each chord change falls on, so
// each chord takes that syllable's beat: chords, melody and lyrics then share one timeline and line
// up by construction rather than by listening.

/// A vocal track: notes on a beat timeline (quarter notes from the start of the tab) and its lyrics.
struct VocalScore: Hashable {
    struct Note: Hashable { var beat: Double; var beats: Double; var midi: Int; var end: Double { beat + beats } }
    struct Bar: Hashable { var start: Double; var beats: Double; var bpm: Double; var marker: String? }
    /// One syllable of the lyrics, sung on `notes[note]`. `hidden` syllables are held-vowel
    /// continuations written like "(e)" — sung, but not shown.
    struct Syllable: Hashable { var note: Int; var text: String; var wordStart: Bool; var lineStart: Bool; var hidden: Bool }

    var songId: Int
    var trackName: String
    var notes: [Note]
    var bars: [Bar]
    var syllables: [Syllable]
    /// Chord names written on another track of the tab, when it has them (as written, not moved to a key).
    var chords: [VocalScores.TimedChord] = []

    /// The tab's typical tempo (median over bars), in quarter notes per minute.
    var bpm: Double {
        let s = bars.map(\.bpm).sorted()
        return s.isEmpty ? 100 : s[s.count / 2]
    }

    /// Lyric lines as lists of syllable indices (hidden ones included, so their notes count).
    var lines: [[Int]] {
        var out: [[Int]] = []
        for (i, s) in syllables.enumerated() {
            if s.lineStart || out.isEmpty { out.append([]) }
            out[out.count - 1].append(i)
        }
        return out.filter { line in line.contains { !syllables[$0].hidden && !syllables[$0].text.isEmpty } }
    }

    /// A line's syllables grouped into words.
    func words(_ line: [Int]) -> [[Int]] {
        var out: [[Int]] = []
        for i in line {
            if syllables[i].wordStart || out.isEmpty { out.append([]) }
            out[out.count - 1].append(i)
        }
        return out
    }

    /// The words of a line as they're shown (hidden syllables left out).
    func text(_ line: [Int]) -> String {
        words(line).map { w in w.filter { !syllables[$0].hidden }.map { syllables[$0].text }.joined() }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

enum VocalScores {

    // MARK: fetching

    /// The song's lead vocal track, when its tab has one with lyrics.
    static func fetch(songId: Int) async -> VocalScore? {
        guard ChordCharts.enabled,
              let page = try? await get(URL(string: "https://www.songsterr.com/a/wsa/song-tab-s\(songId)")!),
              let st = try? ChordCharts.parseState(String(decoding: page, as: UTF8.self)),
              let meta = (st["meta"] as? [String: Any])?["current"] as? [String: Any],
              let revision = meta["revisionId"] as? Int, let image = meta["image"] as? String,
              let tracks = meta["tracks"] as? [[String: Any]]
        else { return nil }
        func track(_ index: Int) async -> [String: Any]? {
            guard let url = URL(string: "https://dqsljvtekg760.cloudfront.net/\(songId)/\(revision)/\(image)/\(index).json"),
                  let data = try? await get(url) else { return nil }
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        for index in vocalTracks(tracks, popular: meta["popularTrackVocals"] as? Int) {
            guard let json = await track(index), var score = parse(json, songId: songId), score.syllables.count >= 12 else { continue }
            // chord names written on the other tracks' beats (pianists' and guitarists' tracks often have them)
            let others = tracks.indices.filter { i in
                let t = tracks[i]
                let what = ((t["instrument"] as? String ?? "") + " " + (t["name"] as? String ?? "")).lowercased()
                return t["isVocalTrack"] as? Bool != true && !what.contains("drum") && !what.contains("percussion")
            }.prefix(10)
            let named = await withTaskGroup(of: [TimedChord].self) { group in
                for i in others { group.addTask { (await track(i)).map(chordNames) ?? [] } }
                var best: [TimedChord] = []
                for await c in group where c.count > best.count { best = c }
                return best
            }
            score.chords = named
            return score
        }
        return nil
    }

    /// Vocal tracks to try, best first: the site's usual vocal track, then lead vocals, then any.
    static func vocalTracks(_ tracks: [[String: Any]], popular: Int?) -> [Int] {
        let vocal = tracks.indices.filter { tracks[$0]["isVocalTrack"] as? Bool == true }
        let lead = vocal.filter { ((tracks[$0]["name"] as? String) ?? "").lowercased().contains("lead") }
        var order: [Int] = []
        for i in ([popular].compactMap { $0 }.filter { vocal.contains($0) }) + lead + vocal where !order.contains(i) { order.append(i) }
        return Array(order.prefix(3))
    }

    private static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("Mozilla/5.0 (Macintosh) DontFret", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: parsing

    /// A Songsterr track (`{measures, tuning, newLyrics, automations}`) as notes, bars and syllables.
    static func parse(_ json: [String: Any], songId: Int) -> VocalScore? {
        guard let measures = json["measures"] as? [[String: Any]], !measures.isEmpty else { return nil }
        let tuning = json["tuning"] as? [Int] ?? [64, 59, 55, 50, 45, 40]
        // tempo changes: (measure, bpm)
        let tempos: [(Int, Double)] = ((json["automations"] as? [String: Any])?["tempo"] as? [[String: Any]] ?? [])
            .compactMap { t in
                guard let m = t["measure"] as? Int, let b = (t["bpm"] as? NSNumber)?.doubleValue, b > 20 else { return nil }
                return (m, b)
            }.sorted { $0.0 < $1.0 }
        var notes: [VocalScore.Note] = []
        var bars: [VocalScore.Bar] = []
        var sig = (4, 4)
        var beat = 0.0
        var bpm = tempos.first?.1 ?? 100
        for (mi, m) in measures.enumerated() {
            if let s = m["signature"] as? [Int], s.count == 2, s[0] > 0, s[1] > 0 { sig = (s[0], s[1]) }
            for (at, b) in tempos where at == mi { bpm = b }
            let length = Double(sig.0) * 4 / Double(sig.1)
            let marker = ((m["marker"] as? [String: Any])?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            bars.append(.init(start: beat, beats: length, bpm: bpm, marker: marker?.isEmpty == false ? marker : nil))
            var t = beat
            let voice = (m["voices"] as? [[String: Any]])?.first
            for b in voice?["beats"] as? [[String: Any]] ?? [] {
                let d = duration(b)
                if b["graceNote"] != nil { continue }
                let sounding = (b["notes"] as? [[String: Any]] ?? []).filter { $0["rest"] as? Bool != true && $0["string"] != nil && $0["fret"] != nil }
                defer { t += d }
                if b["rest"] as? Bool == true || sounding.isEmpty { continue }
                if sounding.allSatisfy({ $0["tie"] as? Bool == true }), !notes.isEmpty {
                    notes[notes.count - 1].beats = t + d - notes[notes.count - 1].beat
                    continue
                }
                // a vocal line has one note at a time; if more are written, the highest is the tune
                let pitches = sounding.compactMap { n -> Int? in
                    guard let s = n["string"] as? Int, let f = n["fret"] as? Int, tuning.indices.contains(s) else { return nil }
                    return tuning[s] + f
                }
                guard let midi = pitches.max() else { continue }
                notes.append(.init(beat: t, beats: d, midi: midi))
            }
            beat += length
        }
        guard notes.count >= 8 else { return nil }
        let lyrics = (json["newLyrics"] as? [[String: Any]] ?? [])
            .filter { ($0["text"] as? String)?.isEmpty == false }
            .sorted { ($0["line"] as? Int ?? 9) < ($1["line"] as? Int ?? 9) }.first
        var syllables: [VocalScore.Syllable] = []
        if let l = lyrics, let text = l["text"] as? String {
            // the lyrics start on this bar (counted from 1) and take one note each from there
            let fromBar = max(0, (l["offset"] as? Int ?? 1) - 1)
            let startBeat = bars.indices.contains(fromBar) ? bars[fromBar].start : 0
            let first = notes.firstIndex { $0.beat >= startBeat - 0.001 } ?? notes.count
            for (k, s) in syllableTokens(text).enumerated() where first + k < notes.count {
                syllables.append(.init(note: first + k, text: s.text, wordStart: s.wordStart, lineStart: s.lineStart, hidden: s.hidden))
            }
        }
        return VocalScore(songId: songId, trackName: json["name"] as? String ?? "Vocals", notes: notes, bars: bars, syllables: syllables)
    }

    /// A beat's length in quarter notes: `duration` [n, d] of a whole note, shortened for tuplets.
    static func duration(_ b: [String: Any]) -> Double {
        let d = b["duration"] as? [Int] ?? [1, 4]
        var q = d.count == 2 && d[1] > 0 ? Double(d[0]) / Double(d[1]) * 4 : 1
        if let n = b["tuplet"] as? Int, n > 1 {
            var p = 1
            while p * 2 < n { p *= 2 }
            q *= Double(p) / Double(n)
        }
        return q
    }

    /// Guitar Pro style lyrics: syllables split by spaces, hyphens and line breaks, one per note.
    /// "[Chorus]" style labels take no note; "(e)" style syllables are sung but not shown.
    static func syllableTokens(_ text: String) -> [(text: String, wordStart: Bool, lineStart: Bool, hidden: Bool)] {
        var out: [(String, Bool, Bool, Bool)] = []
        var cur = ""
        var sawSpace = true, sawLine = true
        var inLabel = false
        func flush() {
            guard !cur.isEmpty else { return }
            let hidden = cur.hasPrefix("(") && cur.hasSuffix(")")
            out.append((cur, sawSpace, sawLine, hidden))
            cur = ""
            sawSpace = false; sawLine = false
        }
        for ch in text {
            if inLabel { if ch == "]" { inLabel = false }; continue }
            switch ch {
            case "[": flush(); inLabel = true
            case "\n", "\r": flush(); sawLine = true; sawSpace = true
            case " ", "\t": flush(); sawSpace = true
            case "-": flush()
            default: cur.append(ch)
            }
        }
        flush()
        return out
    }

    // MARK: timing the chords

    /// A chord on the tab's timeline.
    struct TimedChord: Hashable { var beat: Double; var name: String }

    static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Words of a chart line with where each starts in the line.
    private static func chartWords(_ text: String) -> [(word: String, at: Int, length: Int)] {
        var out: [(String, Int, Int)] = []
        var start = 0, cur = ""
        for (i, ch) in text.enumerated() {
            if ch.isWhitespace {
                if !cur.isEmpty { out.append((cur, start, cur.count)) }
                cur = ""
            } else {
                if cur.isEmpty { start = i }
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append((cur, start, cur.count)) }
        return out.filter { !norm($0.0).isEmpty }
    }

    /// Longest common subsequence of two word lists: the matched index pairs.
    static func lcs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        var L = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                L[i][j] = !a[i].isEmpty && a[i] == b[j] ? L[i + 1][j + 1] + 1 : max(L[i + 1][j], L[i][j + 1])
            }
        }
        var out: [(Int, Int)] = []
        var i = 0, j = 0
        while i < a.count && j < b.count {
            if !a[i].isEmpty && a[i] == b[j] { out.append((i, j)); i += 1; j += 1 }
            else if L[i + 1][j] >= L[i][j + 1] { i += 1 } else { j += 1 }
        }
        return out
    }

    /// Global alignment of two word streams (same word 0, different word 1, skipping a word 0.6):
    /// for each word of `a`, the word of `b` it lines up with. A different word in the same place
    /// counts ("they may see" against "they will see"), since its neighbours hold it in place.
    static func align(_ a: [String], _ b: [String]) -> [Int: Int] {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return [:] }
        let gap: Float = 0.6
        var D = [Float](repeating: 0, count: (n + 1) * (m + 1))
        var B = [UInt8](repeating: 0, count: (n + 1) * (m + 1))
        func at(_ i: Int, _ j: Int) -> Int { i * (m + 1) + j }
        for i in 1...n { D[at(i, 0)] = Float(i) * gap; B[at(i, 0)] = 1 }
        for j in 1...m { D[at(0, j)] = Float(j) * gap; B[at(0, j)] = 2 }
        for i in 1...n {
            for j in 1...m {
                let diag = D[at(i - 1, j - 1)] + (a[i - 1] == b[j - 1] ? 0 : 1)
                let up = D[at(i - 1, j)] + gap, left = D[at(i, j - 1)] + gap
                if diag <= up && diag <= left { D[at(i, j)] = diag; B[at(i, j)] = 0 }
                else if up <= left { D[at(i, j)] = up; B[at(i, j)] = 1 }
                else { D[at(i, j)] = left; B[at(i, j)] = 2 }
            }
        }
        var out: [Int: Int] = [:]
        var i = n, j = m
        while i > 0 && j > 0 {
            switch B[at(i, j)] {
            case 0: out[i - 1] = j - 1; i -= 1; j -= 1
            case 1: i -= 1
            default: j -= 1
            }
        }
        return out
    }

    struct Timing {
        var chords: [TimedChord]
        /// "tab" when the tab itself names its chords, "chart" when they come from the chord chart.
        var source: String
        /// Sung lines with chords lined up on their words, of all sung lines.
        var linesMatched: Int
        var lines: Int
        /// Chart chords placed on a sung word, and all chart chords placed.
        var anchored: Int
        var placed: Int
    }

    /// Each chord of the chart on the tab's timeline: the whole chart's words lined up with the
    /// tab's sung words, each chord on the syllable it's written over. Chords between sung words
    /// (an intro, the end of a line, a solo) keep the song's usual pace from the nearest placed chord.
    /// `names` maps a chart chord name to the one to use (in the recording's key, playable).
    static func time(_ chart: ChordChart, on score: VocalScore, names: (String) -> String?) -> Timing {
        let sung = score.lines
        // the tab's words, in order
        var sWords: [(norm: String, syllables: [Int], line: Int)] = []
        for (li, line) in sung.enumerated() {
            for w in score.words(line) {
                let n = norm(w.filter { !score.syllables[$0].hidden }.map { score.syllables[$0].text }.joined())
                if !n.isEmpty { sWords.append((n, w, li)) }
            }
        }
        // the chart's words and chords, in order. Chord-only lines whose chords mostly never appear
        // over words are dropped (charts sometimes end with a table of the chords in another key).
        let all = chart.sections.flatMap(\.lines)
        let worded = Set(all.filter { !chartWords($0.text ?? "").isEmpty }.flatMap { $0.chords.map(\.name) })
        var cWords: [String] = []
        var cChords: [(name: String, word: Int?, k: Int)] = []
        for l in all {
            let words = chartWords(l.text ?? "")
            if words.isEmpty, !worded.isEmpty, l.chords.filter({ worded.contains($0.name) }).count * 2 < l.chords.count { continue }
            let base = cWords.count
            cWords += words.map { norm($0.word) }
            for ch in l.chords {
                guard let name = names(ch.name) else { continue }
                guard var w = words.lastIndex(where: { $0.at <= ch.pos }) ?? (words.isEmpty ? nil : 0) else {
                    cChords.append((name, nil, 0)); continue
                }
                var k = max(0, ch.pos - words[w].at)
                if k >= words[w].length {
                    // between words: the chord belongs to the next one; after the last, to nothing
                    guard w + 1 < words.count else { cChords.append((name, nil, 0)); continue }
                    w += 1; k = 0
                }
                cChords.append((name, base + w, k))
            }
        }
        let pairs = align(cWords, sWords.map(\.norm))
        func syllableBeat(_ sw: Int, char k: Int) -> Double {
            var pos = 0
            var syl = sWords[sw].syllables[0]
            for s in sWords[sw].syllables where !score.syllables[s].hidden {
                if pos <= k { syl = s }
                pos += score.syllables[s].text.count
            }
            return score.notes[score.syllables[syl].note].beat
        }
        var beats: [Double?] = []
        for c in cChords {
            if let w = c.word, let sw = pairs[w] { beats.append(syllableBeat(sw, char: c.k)) } else { beats.append(nil) }
        }
        let anchored = beats.compactMap { $0 }.count

        // the song's pace: the usual time between placed chords
        let placedBeats = beats.compactMap { $0 }
        let steps = zip(placedBeats, placedBeats.dropFirst()).map { $1 - $0 }.filter { $0 >= 0.75 }.sorted()
        let pace = steps.isEmpty ? 4 : min(8, max(1, steps[steps.count / 2]))
        let songEnd = score.bars.last.map { $0.start + $0.beats } ?? 0
        var i = 0
        while i < beats.count {
            guard beats[i] == nil else { i += 1; continue }
            var j = i
            while j + 1 < beats.count && beats[j + 1] == nil { j += 1 }
            let n = j - i + 1
            let a = i > 0 ? beats[i - 1] : nil, b = j + 1 < beats.count ? beats[j + 1] : nil
            for k in 0..<n {
                switch (a, b) {
                case let (a?, b?) where b > a:
                    let even = (b - a) / Double(n + 1)
                    beats[i + k] = even <= pace * 1.5 ? a + even * Double(k + 1) : a + pace * Double(k + 1)
                case let (a?, _):
                    beats[i + k] = a + pace * Double(k + 1)
                case let (nil, b?):
                    let back = b - pace * Double(n - k)
                    beats[i + k] = back >= 0 ? back : b * Double(k) / Double(n)
                default: break
                }
            }
            i = j + 1
        }
        var placed: [(beat: Double, name: String)] = []
        for (b, c) in zip(beats, cChords) {
            if let b, b <= songEnd { placed.append((b, c.name)) }
        }

        // sung lines the chart didn't write out again (a repeated chorus): the chords of the line
        // they repeat, at the same places in the line
        let lineStart = sung.map { score.notes[score.syllables[$0.first!].note].beat }
        let lineEnd = sung.map { score.notes[score.syllables[$0.last!].note].end }
        let covered = Set(pairs.values.map { sWords[$0].line })
        let lineNorms = sung.map { l in score.words(l).map { w in norm(w.map { score.syllables[$0].text }.joined()) } }
        for li in sung.indices where !covered.contains(li) {
            var source: Int?
            var bestSim = 0.75
            for ci in covered.sorted(by: { abs($0 - li) < abs($1 - li) }) {
                let common = Double(lcs(lineNorms[li], lineNorms[ci]).count)
                let sim = 2 * common / Double(max(1, lineNorms[li].count + lineNorms[ci].count))
                if sim > bestSim + 0.001 || (source == nil && sim >= bestSim) { bestSim = sim; source = ci }
            }
            guard let src = source else { continue }
            let next = li + 1 < sung.count ? lineStart[li + 1] : songEnd
            let srcNext = src + 1 < sung.count ? lineStart[src + 1] : songEnd
            let offset = lineStart[li] - lineStart[src]
            let copied = placed.filter { $0.beat >= lineStart[src] - 0.5 && $0.beat < min(srcNext, lineEnd[src] + 2) }
                .map { (beat: $0.beat + offset, name: $0.name) }.filter { $0.beat < next }
            guard !copied.isEmpty else { continue }
            placed.removeAll { $0.beat >= lineStart[li] - 0.5 && $0.beat < min(next, lineEnd[li] + 2) }
            placed += copied
        }
        let chords = snapped(placed, score)
        return Timing(chords: chords, source: "chart", linesMatched: covered.count, lines: sung.count, anchored: anchored, placed: cChords.count)
    }

    /// Chords put on beats: a chord that lands on another's beat moves on a beat (or is dropped if
    /// that's more than two beats from where it belongs); repeats of the same chord merge.
    static func snapped(_ placed: [(beat: Double, name: String)], _ score: VocalScore, exact: Bool = false) -> [TimedChord] {
        var out: [TimedChord] = []
        for p in placed.enumerated().sorted(by: { ($0.element.beat, $0.offset) < ($1.element.beat, $1.offset) }).map(\.element) {
            // the tab's own chord names are already on their beats: only tidied to half beats
            func snap(_ b: Double, _ s: VocalScore) -> Double { exact ? (b * 2).rounded() / 2 : VocalScores.snap(b, s) }
            var b = snap(p.beat, score)
            if let last = out.last, b <= last.beat {
                if last.name == p.name { continue }
                b = last.beat + 1
                if b - snap(p.beat, score) > 2 { continue }
            }
            if out.last?.name == p.name { continue }
            out.append(.init(beat: b, name: p.name))
        }
        return out
    }

    static func bar(at beat: Double, _ score: VocalScore) -> VocalScore.Bar? {
        score.bars.last { $0.start <= beat + 0.001 } ?? score.bars.first
    }

    /// Chord changes land on a beat; within a beat of a bar line they move to it, within half a beat
    /// of the middle of a 4/4 bar to that.
    static func snap(_ beat: Double, _ score: VocalScore) -> Double {
        if let next = bar(at: beat + 1.0, score), abs(beat - next.start) <= 1.0 { return next.start }
        if let cur = bar(at: beat, score) {
            if abs(beat - cur.start) <= 1.0 { return cur.start }
            if cur.beats == 4, abs(beat - (cur.start + 2)) <= 0.5 { return cur.start + 2 }
        }
        return (beat + 0.001).rounded()
    }

    /// Chord names written on the tab's own beats (a pianist's or guitarist's track), on the tab's
    /// timeline. These are exact, so they're used instead of the chart when there are enough.
    static func chordNames(_ json: [String: Any]) -> [TimedChord] {
        guard let measures = json["measures"] as? [[String: Any]] else { return [] }
        var out: [TimedChord] = []
        var sig = (4, 4)
        var beat = 0.0
        for m in measures {
            if let s = m["signature"] as? [Int], s.count == 2, s[0] > 0, s[1] > 0 { sig = (s[0], s[1]) }
            for v in m["voices"] as? [[String: Any]] ?? [] {
                var t = beat
                for b in v["beats"] as? [[String: Any]] ?? [] {
                    defer { if b["graceNote"] == nil { t += duration(b) } }
                    let raw = ((b["chord"] as? [String: Any])?["text"] as? String) ?? ((b["text"] as? [String: Any])?["text"] as? String)
                    guard let text = raw?.trimmingCharacters(in: CharacterSet(charactersIn: " ()*")), !text.isEmpty, text.count <= 12,
                          !text.contains(" "), ChordSymbol.parse(text.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")) != nil
                    else { continue }
                    out.append(.init(beat: t, name: text))
                }
            }
            beat += Double(sig.0) * 4 / Double(sig.1)
        }
        return out.sorted { $0.beat < $1.beat }
    }

    /// The tab's own chord names, moved to the recording's key: the shift whose chords sound most like
    /// the chart's (already in the recording's key).
    static func tabTiming(_ score: VocalScore, chart: ChordChart, chartShift: Int, melodyShift: Int? = nil) -> Timing? {
        let firstSung = score.syllables.first.map { score.notes[$0.note].beat } ?? 0
        let lastSung = score.syllables.last.map { score.notes[$0.note].end } ?? 0
        let sungBars = max(1, score.bars.filter { $0.start >= firstSung - 4 && $0.start <= lastSung }.count)
        let within = score.chords.filter { $0.beat >= firstSung - 4 && $0.beat <= lastSung + 4 }
        // one named chord every two bars or so, all through the singing
        guard within.count * 2 >= sungBars else { return nil }
        func histogram(_ names: [String], shift: Int) -> [Double] {
            var h = [Double](repeating: 0, count: 12)
            for n in names { for pc in ChordSymbol.parse(n)?.pitchClasses ?? [] { h[((pc + shift) % 12 + 12) % 12] += 1 } }
            return h
        }
        let chartNames = chart.sections.flatMap { $0.lines.flatMap { $0.chords.map(\.name) } }
        let target = histogram(chartNames, shift: chartShift)
        let tabNames = score.chords.map(\.name)
        // the key the chord names are written in: with the tune's key known, the one that puts the
        // tune on their notes (names can be written for a capo while the notes aren't); otherwise the
        // one that sounds most like the chart's chords
        var k = 0
        var bestFit = -1.0
        let tn = sqrt(target.reduce(0) { $0 + $1 * $1 })
        for shift in -6...5 {
            let h = histogram(tabNames, shift: shift)
            var fit = 0.0
            for pc in 0..<12 { fit += h[pc] * target[pc] }
            let hn = sqrt(h.reduce(0) { $0 + $1 * $1 })
            fit /= max(1e-9, hn * tn)
            if let m = melodyShift {
                let moved = score.chords.compactMap { c in ChordSymbol.parse(c.name).map { TimedChord(beat: c.beat, name: $0.transposed(by: shift).displayName) } }
                fit = chordToneFit(score, chords: moved, melodyShift: m) + 0.05 * fit
            }
            if fit > bestFit { bestFit = fit; k = shift }
        }
        var placed: [(beat: Double, name: String)] = []
        for c in score.chords {
            let clean = c.name.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
            let n: String = ChordSymbol.parse(clean)?.transposed(by: k).displayName ?? clean
            if let p = ChordCharts.playable(n) { placed.append((c.beat, p)) }
        }
        // passing chords shorter than a beat (a pianist's quick changes) fold into the chord before,
        // so every chord can be strummed
        var chords = snapped(placed, score, exact: true)
        var k2 = 1
        while k2 < chords.count {
            let next = k2 + 1 < chords.count ? chords[k2 + 1].beat : .infinity
            if next - chords[k2].beat < 1 { chords.remove(at: k2) } else { k2 += 1 }
        }
        chords = chords.enumerated().filter { $0.offset == 0 || chords[$0.offset - 1].name != $0.element.name }.map(\.element)
        let lines = score.lines.count
        return Timing(chords: chords, source: "tab", linesMatched: lines, lines: lines, anchored: placed.count, placed: placed.count)
    }

    // MARK: building the song

    /// How far (semitones) the tab's melody must move to fit the chords: the shift that puts the most
    /// sung time on notes of the chord playing under it. Returns the shift and the share it reaches.
    static func melodyShift(_ score: VocalScore, chords: [TimedChord]) -> (shift: Int, fit: Double) {
        var best = (0, -1.0)
        for k in -6...5 {
            let f = chordToneFit(score, chords: chords, melodyShift: k)
            if f > best.1 { best = (k, f) }
        }
        return best
    }

    /// Share of the sung time (long notes count up to two beats) on a note of the chord playing under it.
    static func chordToneFit(_ score: VocalScore, chords: [TimedChord], melodyShift k: Int) -> Double {
        guard !chords.isEmpty else { return 0 }
        let pcs = chords.map { Set(ChordSymbol.parse($0.name)?.pitchClasses ?? []) }
        var hit = 0.0, total = 0.0
        var c = 0
        for n in score.notes {
            while c + 1 < chords.count && chords[c + 1].beat <= n.beat + 0.01 { c += 1 }
            let w = min(2, n.beats)
            total += w
            if pcs[c].contains(((n.midi + k) % 12 + 12) % 12) { hit += w }
        }
        return total > 0 ? hit / total : 0
    }

    /// How far the tab's tune must move to be in the recording's key, judged by the notes heard sung
    /// in the recording: the shift whose note-name profile matches theirs, when one clearly does.
    /// (Chords alone can't always tell: a song on two or three chords fits several keys.)
    static func recordingShift(_ score: VocalScore, heard: [HeardNote]) -> (shift: Int, fit: Double, next: Double)? {
        guard heard.count >= 15 else { return nil }
        func profile(_ notes: [(Int, Double)]) -> [Double] {
            var h = [Double](repeating: 0, count: 12)
            for (m, w) in notes { h[(m % 12 + 12) % 12] += w }
            let n = sqrt(h.reduce(0) { $0 + $1 * $1 })
            return h.map { $0 / max(1e-9, n) }
        }
        let rec = profile(heard.map { ($0.midi, $0.end - $0.start) })
        let tune = profile(score.notes.map { ($0.midi, min(2, $0.beats)) })
        var fits: [(Int, Double)] = []
        for k in -6...5 {
            var f = 0.0
            for pc in 0..<12 { f += tune[pc] * rec[((pc + k) % 12 + 12) % 12] }
            fits.append((k, f))
        }
        fits.sort { $0.1 > $1.1 }
        guard fits[0].1 >= 0.7, fits[0].1 - fits[1].1 >= 0.05 else { return nil }
        return (fits[0].0, fits[0].1, fits[1].1)
    }

    /// The song as written in the tab: its bars and sections, the chart's chords on the syllables
    /// they're written over, the melody and the lyrics. Sounding pitch, no capo.
    struct Built {
        var sections: [SongSection]
        var bpm: Int
        var beatsPerBar: Int
        var melody: [MelodyNote]
        var lyrics: [LyricLine]
        var timing: Timing
        var melodyFit: Double
        /// The tune's key came from the notes heard in the recording (not just from the chords).
        var keyFromRecording = false
    }

    /// `heard`: the notes heard sung in the recording, which settle the tune's key.
    static func build(_ score: VocalScore, chart: ChordChart, chartShift: Int, heard: [HeardNote] = [], tabChords: Bool = true) -> Built? {
        let key = recordingShift(score, heard: heard)
        let timing = (tabChords ? tabTiming(score, chart: chart, chartShift: chartShift, melodyShift: key?.shift) : nil) ?? time(chart, on: score) { raw in
            let n = ChordSymbol.parse(raw).map { $0.transposed(by: chartShift).displayName } ?? raw
            return ChordCharts.playable(n)
        }
        var chords = timing.chords
        // too little of the chart could be put on the tab's words: this isn't the same arrangement
        guard chords.count >= 3, timing.lines > 0, Double(timing.linesMatched) / Double(timing.lines) >= 0.5 else { return nil }
        let (shift, fit) = key.map { ($0.shift, chordToneFit(score, chords: chords, melodyShift: $0.shift)) } ?? melodyShift(score, chords: chords)
        // the tune and the chords don't go together: not the same song or version
        guard fit >= 0.4 else { return nil }

        // skip silent bars before anything happens; the first chord covers the bar it starts in
        let firstNote = score.notes.first?.beat ?? 0
        let firstChord = chords[0].beat
        let startBar = score.bars.last { $0.start <= min(firstNote, firstChord) + 0.001 } ?? score.bars[0]
        let zero = startBar.start
        chords[0].beat = min(chords[0].beat, zero)
        let lastNote = score.notes.last?.end ?? 0
        let kept = score.bars.filter { $0.start >= zero - 0.001 && $0.start < max(lastNote, chords.last!.beat + 1) + 0.001 }

        // meter: the commonest bar length
        var counts: [Int: Int] = [:]
        for b in kept { counts[Int(b.beats.rounded()), default: 0] += 1 }
        let meter = max(2, counts.max { $0.value < $1.value }?.key ?? 4)

        // bars → chord tokens, grouped into sections at the tab's markers
        var sections: [SongSection] = []
        var tokens: [String] = []
        var name = startBar.marker ?? "Intro"
        func flush() {
            if !tokens.isEmpty { sections.append(SongSection(name: String(name.prefix(24)), chords: tokens.joined(separator: " "))) }
            tokens = []
        }
        for (i, b) in kept.enumerated() {
            if i > 0, let m = b.marker { flush(); name = m }
            let end = b.start + b.beats
            // chord changes inside this bar
            var cuts = [b.start] + chords.map(\.beat).filter { $0 > b.start + 0.01 && $0 < end - 0.01 }
            cuts.append(end)
            for k in 0..<(cuts.count - 1) {
                let at = cuts[k]
                let c = chords.last { $0.beat <= at + 0.01 }?.name ?? chords[0].name
                let len = cuts[k + 1] - at
                let beats = (len * 2).rounded() / 2
                guard beats > 0 else { continue }
                tokens.append(cuts.count == 2 && Int(beats) == meter && beats == Double(meter) ? c : "\(c):\(formatBeats(beats))")
            }
        }
        flush()

        let melody = score.notes.filter { $0.end > zero }.map {
            MelodyNote(start: $0.beat - zero, beats: $0.beats, midi: $0.midi + shift)
        }
        let lyrics: [LyricLine] = score.lines.map { line in
            let words = score.words(line)
            var parts: [LyricPart] = []
            for w in words {
                let shown = w.filter { !score.syllables[$0].hidden }
                for (k, s) in shown.enumerated() {
                    let syl = score.syllables[s]
                    parts.append(LyricPart(start: score.notes[syl.note].beat - zero, text: syl.text + (k == shown.count - 1 ? " " : "")))
                }
            }
            let start = score.notes[score.syllables[line.first!].note].beat - zero
            let end = score.notes[score.syllables[line.last!].note].end - zero
            if var last = parts.popLast() { last.text = String(last.text.dropLast()); parts.append(last) }
            return LyricLine(start: start, beats: max(0.5, end - start), text: score.text(line), parts: parts)
        }.filter { $0.end > 0 }
        return Built(sections: sections, bpm: Int(score.bpm.rounded()), beatsPerBar: meter, melody: melody, lyrics: lyrics,
                     timing: timing, melodyFit: fit, keyFromRecording: key != nil)
    }

    /// `base` (the song as worked out from the recording) rebuilt on the tab's timeline.
    static func song(_ base: Song, built: Built, useCapo: Bool) -> Song {
        var s = base
        s.capo = 0
        s.sections = built.sections
        s.bpm = built.bpm
        if s.beatsPerBar != built.beatsPerBar {
            s.beatsPerBar = built.beatsPerBar
            s.strum = built.beatsPerBar == 3 ? "D-DUDU" : "D-DU-UDU"
            s.feel = nil
        }
        s.melody = built.melody
        s.melodySource = "score"
        s.lyrics = built.lyrics
        s.lyricsSource = "score"
        s.note = "Chords from a Songsterr chord chart, timed to the words they're sung on; melody and lyrics from the song's Songsterr vocal transcription, by its contributors. Check it by ear and tap Edit to fix anything."
        let capo = useCapo ? Transcriber.easiestCapo(Set(s.uniqueChords)) : 0
        if capo > 0 { s = s.transposed(by: -capo); s.capo = capo }
        return s
    }
}
