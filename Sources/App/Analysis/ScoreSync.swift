import Foundation

// Lining a song's written-out timeline (chords and melody from its vocal transcription) up with a
// recording, the way score-following and chord-sync systems do: describe every beat of both by
// which notes sound (chroma), then find the cheapest monotonic path through the two with dynamic
// time warping (DTW), which lets the recording speed up, slow down or hold a note longer.
// From the path, every written beat gets a time in the recording, and how well the path fits says
// whether the transcription is this recording at all.

enum ScoreSync {
    /// The least fit to trust a whole-song alignment. On 30-second previews, other songs' transcriptions
    /// reached up to 0.70 and the right ones 0.59–0.84 (`--sync-bench`); a whole song has far more to go
    /// on, but this stays above every wrong one seen.
    static let wholeSongFit = 0.72
    struct Map {
        /// Song beats (the written timeline) and their times in the recording, both increasing.
        var beats: [Double]
        var times: [Double]
        /// Mean likeness (0–1) of the written beats to the recording beats they were matched with.
        var fit: Double
        /// Share of the written song that was matched (a preview covers only part of it).
        var coverage: Double

        /// The recording time of a written beat (nil outside the matched part).
        func time(atBeat b: Double) -> Double? {
            guard let first = beats.first, let last = beats.last, b >= first - 0.01, b <= last + 0.01 else { return nil }
            var lo = 0, hi = beats.count - 1
            while hi - lo > 1 { let mid = (lo + hi) / 2; if beats[mid] <= b { lo = mid } else { hi = mid } }
            let span = beats[hi] - beats[lo]
            let f = span > 0 ? (b - beats[lo]) / span : 0
            return times[lo] + f * (times[hi] - times[lo])
        }
    }

    /// A 24-value profile (12 upper notes, 12 bass notes) for each beat of the written song.
    static func writtenProfiles(sections: [SongSection], beatsPerBar: Int, melody: [MelodyNote]) -> [[Float]] {
        var chords: [(start: Double, beats: Double, name: String)] = []
        var at = 0.0
        for sec in sections {
            for _ in 0..<max(1, sec.repeats) {
                for t in sec.tokens(beatsPerBar: beatsPerBar) { chords.append((at, t.beats, t.chord)); at += t.beats }
            }
        }
        let total = Int(at.rounded(.up))
        guard total > 0 else { return [] }
        var out = [[Float]](repeating: [Float](repeating: 0, count: 24), count: total)
        var c = 0
        for b in 0..<total {
            let mid = Double(b) + 0.5
            while c + 1 < chords.count && chords[c + 1].start <= mid { c += 1 }
            if let sym = ChordSymbol.parse(chords[c].name) {
                for (k, pc) in sym.pitchClasses.enumerated() { out[b][pc] += k == 0 ? 1 : 0.8 }
                out[b][12 + (sym.bass ?? sym.root)] += 1
            }
        }
        for n in melody {
            let from = max(0, Int(n.start.rounded(.down))), to = min(total - 1, Int((n.end - 0.01).rounded(.down)))
            guard from <= to else { continue }
            for b in from...to { out[b][((n.midi % 12) + 12) % 12] += 0.6 }
        }
        return out.map(unit)
    }

    /// The same profile for each beat of a recording, from the beat chroma the transcriber heard.
    static func heardProfiles(_ tr: Transcription) -> [[Float]] {
        zip(tr.beatTreble, tr.beatBass).map { t, b in unit(t + b.map { $0 * 0.7 }) }
    }

    private static func unit(_ v: [Float]) -> [Float] {
        let n = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return n > 0 ? v.map { $0 / n } : v
    }

    /// Lines the written song up with the recording. `partial`: the recording is only part of the
    /// song (a preview), so it may start and end anywhere in the written song; otherwise both run
    /// from start to end, give or take a few bars of intro and outro.
    static func align(sections: [SongSection], beatsPerBar: Int, bpm: Int, melody: [MelodyNote], to tr: Transcription, partial: Bool) -> Map? {
        var written = writtenProfiles(sections: sections, beatsPerBar: beatsPerBar, melody: melody)
        var heard = heardProfiles(tr)
        var heardTimes = Array(tr.beatTimes.prefix(heard.count))
        guard written.count >= 8, heard.count >= 8, heardTimes.count == heard.count else { return nil }
        // the recording's beat may be counted at double or half the written tempo: pair beats up
        // until both run at about the same rate, so the warp only has to follow tempo drift
        var writtenStep = 1
        let ratio = tr.bpm / Double(max(1, bpm))
        if ratio > 1.45 {
            let k = ratio > 2.9 ? 4 : 2
            heard = stride(from: 0, to: heard.count - k + 1, by: k).map { i in unit((0..<k).reduce([Float](repeating: 0, count: 24)) { acc, d in zip(acc, heard[i + d]).map { $0 + $1 } }) }
            heardTimes = stride(from: 0, to: heardTimes.count - k + 1, by: k).map { heardTimes[$0] }
        } else if ratio < 0.69 {
            writtenStep = ratio < 0.35 ? 4 : 2
            written = stride(from: 0, to: written.count - writtenStep + 1, by: writtenStep).map { i in
                unit((0..<writtenStep).reduce([Float](repeating: 0, count: 24)) { acc, d in zip(acc, written[i + d]).map { $0 + $1 } })
            }
        }
        let n = written.count, m = heard.count
        guard n >= 4, m >= 4 else { return nil }
        // cost of matching written beat i with heard beat j: 1 − cosine likeness
        var cost = [Float](repeating: 0, count: n * m)
        for i in 0..<n { for j in 0..<m {
            var dot: Float = 0
            for k in 0..<24 { dot += written[i][k] * heard[j][k] }
            cost[i * m + j] = 1 - dot
        } }
        // steps (1,1), (2,1) and (1,2): the tempo may drift between half and double, no further
        let inf = Float.greatestFiniteMagnitude / 4
        var D = [Float](repeating: inf, count: n * m)
        var B = [UInt8](repeating: 0, count: n * m)
        let slack = partial ? n : min(n, 6 * beatsPerBar / writtenStep + 1)   // written beats that may be skipped at the start
        let heardSlack = partial ? 0 : min(m, 8)
        for i in 0..<slack { D[i * m] = cost[i * m] + (partial ? 0 : 0.3 * Float(i)) }
        for j in 1..<max(1, heardSlack) { D[j] = cost[j] + 0.3 * Float(j) }
        for i in 0..<n {
            for j in 0..<m where !(i < slack && j == 0) && !(i == 0 && j < heardSlack) {
                let c = cost[i * m + j]
                var best = inf, step: UInt8 = 0
                if i >= 1 && j >= 1, D[(i - 1) * m + j - 1] < inf { let v = D[(i - 1) * m + j - 1] + c; if v < best { best = v; step = 1 } }
                if i >= 2 && j >= 1, D[(i - 2) * m + j - 1] < inf { let v = D[(i - 2) * m + j - 1] + cost[(i - 1) * m + j] + c; if v < best { best = v; step = 2 } }
                if i >= 1 && j >= 2, D[(i - 1) * m + j - 2] < inf { let v = D[(i - 1) * m + j - 2] + cost[i * m + j - 1] + c; if v < best { best = v; step = 3 } }
                if best < inf { D[i * m + j] = best; B[i * m + j] = step }
            }
        }
        // the end: the last heard beat, at any written beat (preview) or near the end of both
        var end: (Int, Int)? = nil
        var endCost = inf
        let lastRows = partial ? Array(0..<n) : Array(max(0, n - slack)..<n)
        for i in lastRows where D[i * m + m - 1] < inf {
            // compare paths by their mean cost per heard beat, so where it ends doesn't decide alone
            let v = D[i * m + m - 1] / Float(m) + (partial ? 0 : 0.002 * Float(n - 1 - i))
            if v < endCost { endCost = v; end = (i, m - 1) }
        }
        if !partial {
            for j in max(0, m - heardSlack)..<m where D[(n - 1) * m + j] < inf {
                let v = D[(n - 1) * m + j] / Float(j + 1) + 0.002 * Float(m - 1 - j)
                if v < endCost { endCost = v; end = (n - 1, j) }
            }
        }
        guard var (i, j) = end else { return nil }
        var pairs: [(Int, Int)] = [(i, j)]
        while B[i * m + j] != 0 {
            switch B[i * m + j] {
            case 1: i -= 1; j -= 1
            case 2: pairs.append((i - 1, j)); i -= 2; j -= 1
            default: pairs.append((i, j - 1)); i -= 1; j -= 2
            }
            pairs.append((i, j))
        }
        pairs.reverse()
        // one time per written beat: the first heard beat it was matched with
        var beats: [Double] = [], times: [Double] = []
        var likeness: Double = 0
        for (wi, hj) in pairs {
            likeness += Double(1 - cost[wi * m + hj])
            let b = Double(wi * writtenStep)
            if let last = beats.last, b <= last { continue }
            if let lt = times.last, heardTimes[hj] <= lt { continue }
            beats.append(b); times.append(heardTimes[hj])
        }
        guard beats.count >= 4 else { return nil }
        return Map(beats: beats, times: times, fit: likeness / Double(pairs.count),
                   coverage: (beats.last! - beats.first!) / Double(max(1, n * writtenStep)))
    }
}
