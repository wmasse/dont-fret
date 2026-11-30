import SwiftUI

/// The line being sung, karaoke-style: the words fill with colour as the line goes by, with the
/// next line underneath. `beat` is the song beat playing now (nil: stopped).
struct KaraokeLines: View {
    var lines: [LyricLine]
    var beat: Double?
    var size: CGFloat = 22
    var alignment: HorizontalAlignment = .center

    var body: some View {
        let idx = beat.flatMap { Lyrics.current(lines, at: $0) }
        let line = idx.map { lines[$0] }
        // between lines (or before the first): show what's coming
        let singing = line.map { !$0.text.isEmpty && (beat ?? 0) < $0.end + 1 } ?? false
        let upcoming = lines[((idx ?? -1) + 1)...].first { !$0.text.isEmpty }
        let progress = line.map { l in min(1, max(0, ((beat ?? 0) - l.start) / max(0.25, l.beats))) } ?? 0
        VStack(alignment: alignment, spacing: 6) {
            if singing, let line {
                wipe(line.text, progress: progress)
                    .id(idx)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            } else {
                Text(beat == nil ? "♪" : "♪  ♪  ♪").font(Theme.font(size, .bold)).foregroundStyle(Theme.textFaint)
            }
            Text(upcoming?.text ?? " ")
                .font(Theme.font(size * 0.62, .medium)).foregroundStyle(Theme.textFaint)
                .lineLimit(1)
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
        .animation(.easeOut(duration: 0.18), value: idx)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(singing ? (line?.text ?? "") : "Instrumental")
    }

    private func wipe(_ text: String, progress: Double) -> some View {
        Text(text).font(Theme.font(size, .bold)).foregroundStyle(Theme.textDim)
            .lineLimit(2)
            .overlay {
                GeometryReader { g in
                    Text(text).font(Theme.font(size, .bold)).foregroundStyle(Theme.accent)
                        .lineLimit(2)
                        .frame(width: g.size.width, height: g.size.height, alignment: Alignment(horizontal: alignment, vertical: .center))
                        .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * progress) }
                }
            }
    }
}

/// Karaoke lines that follow a `ProgressionPlayer` (Hear the Chords).
struct PlayerKaraoke: View {
    var player: ProgressionPlayer
    var lines: [LyricLine]
    var size: CGFloat = 22
    var alignment: HorizontalAlignment = .center

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !player.playing)) { ctx in
            KaraokeLines(lines: lines, beat: player.beat(at: ctx.date), size: size, alignment: alignment)
        }
    }
}

/// Karaoke lines that follow the Play Along clock.
struct GameKaraoke: View {
    var clock: PlayClock
    var lines: [LyricLine]
    var size: CGFloat = 24
    var body: some View {
        KaraokeLines(lines: lines, beat: clock.beat, size: size)
    }
}

/// A bar along the bottom of the song page while the song plays, so the words are on screen
/// whichever Hear button started it.
struct KaraokeBar: View {
    var player: ProgressionPlayer
    var lines: [LyricLine]
    var body: some View {
        if player.playing {
            PlayerKaraoke(player: player, lines: lines, size: 22)
                .padding(.vertical, 14).padding(.horizontal, 24)
                .frame(maxWidth: 760)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .padding(.bottom, 16).padding(.horizontal, 36)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// The whole lyrics on the song page, the line being sung highlighted as the song plays.
struct LyricsCard: View {
    @Environment(ProgressStore.self) var progress
    var player: ProgressionPlayer
    var song: Song
    var tempo: Double = 1
    @State private var fixing = false

    var body: some View {
        let lines = song.lyrics ?? []
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Lyrics", subtitle: "Sing along — the words follow the song when you press Hear.") {
                HStack(spacing: 8) {
                    if song.isCustom {
                        Button { player.stop(); fixing = true } label: { Label("Fix Words", systemImage: "pencil") }
                            .buttonStyle(SecondaryButtonStyle())
                            .help("Correct any misheard or wrong words")
                    }
                    HearChordsButton(player: player, song: song, tempo: tempo, label: "Sing Along")
                }
            }
            if lines.contains(where: { $0.parts != nil }) {
                if song.melodyFromScore { MelodyMixControls(player: player) }
                ChordLyricSheet(player: player, song: song, height: 340)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.surface2))
            } else {
            TimelineView(.animation(minimumInterval: 1.0 / 10, paused: !player.playing)) { ctx in
                let cur = player.beat(at: ctx.date).flatMap { Lyrics.current(lines, at: $0) }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                                if !l.text.isEmpty {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Text(MelodyStrip.barLabel(l.start, meter: song.beatsPerBar))
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.textFaint)
                                            .frame(width: 34, alignment: .trailing)
                                        Text(l.text).font(Theme.font(14, i == cur ? .bold : .regular))
                                            .foregroundStyle(i == cur ? Theme.accent : Theme.text)
                                    }
                                    .id(i)
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 220)
                    .onChange(of: cur) { _, c in
                        guard let c else { return }
                        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(c, anchor: UnitPoint(x: 0, y: 0.35)) }
                    }
                }
            }
            }
            Text(footnote).font(Theme.font(11)).foregroundStyle(song.lyricsHeard ? Theme.textDim : Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 20, radius: 20)
        .sheet(isPresented: $fixing) { LyricsFixSheet(songID: song.id).environment(progress) }
    }

    private var footnote: String {
        switch song.lyricsSource {
        case "heard": return "Written down from the words heard sung in the recording, on your Mac. Some may be misheard: tap Fix Words to correct them."
        case "edited": return "Written down from the recording and corrected by you."
        case "score": return "Lyrics and melody from the song's Songsterr vocal transcription, by its contributors. Each chord sits over the syllable it changes on."
        default: return "Time-synced lyrics from LRCLIB, a free community lyrics database, lined up with the recording automatically."
        }
    }
}

/// Correct a song's lyrics line by line. The timing of each line stays as it is; only the words change.
struct LyricsFixSheet: View {
    @Environment(ProgressStore.self) var progress
    @Environment(\.dismiss) var dismiss
    var songID: String
    @State private var texts: [String] = []
    @State private var loaded = false

    private var song: Song? { progress.song(id: songID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Fix Words").font(Theme.font(20, .bold)).foregroundStyle(Theme.text)
            Text("Change any word that's wrong. Each line keeps its place in the song; clear a line to hide it.")
                .font(Theme.font(12)).foregroundStyle(Theme.textDim)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(texts.indices, id: \.self) { i in
                        HStack(spacing: 10) {
                            Text(label(i)).font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.textFaint).frame(width: 34, alignment: .trailing)
                            TextField("", text: $texts[i]).textFieldStyle(.roundedBorder).font(Theme.font(14))
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(minHeight: 260, maxHeight: 420)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
        .background(Theme.bg)
        .onAppear {
            guard !loaded, let s = song else { return }
            loaded = true
            texts = (s.lyrics ?? []).map(\.text)
        }
    }

    private func label(_ i: Int) -> String {
        guard let s = song, let lines = s.lyrics, i < lines.count else { return "" }
        return MelodyStrip.barLabel(lines[i].start, meter: s.beatsPerBar)
    }

    private func save() {
        guard var s = song, var lines = s.lyrics, lines.count == texts.count else { dismiss(); return }
        var changed = false
        for i in lines.indices {
            let t = texts[i].trimmingCharacters(in: .whitespaces)
            // the syllable timings belong to the old words: a changed line is shown as a whole
            if t != lines[i].text { lines[i].text = t; lines[i].parts = nil; changed = true }
        }
        if changed {
            s.lyrics = lines
            if s.lyricsSource == "heard" { s.lyricsSource = "edited" }
            progress.addCustomSong(s)
        }
        dismiss()
    }
}

extension MelodyStrip {
    /// "12" for a line starting on bar 12; "12.3" on its third beat.
    static func barLabel(_ beat: Double, meter: Int) -> String {
        let bar = Int(beat) / max(1, meter) + 1
        let b = Int(beat) % max(1, meter) + 1
        return b == 1 ? "\(bar)" : "\(bar).\(b)"
    }
}

/// The lyrics with each chord written over the syllable it changes on, like a songbook, and the
/// parts with no words as rows of chords. While the song plays, the line being sung lights up
/// syllable by syllable and the chord playing now is marked.
struct ChordLyricSheet: View {
    var player: ProgressionPlayer
    var song: Song
    var height: CGFloat = 300

    struct Cell: Hashable { var chord: String?; var text: String; var start: Double }
    struct Row: Hashable {
        var start: Double
        var section: String?
        /// Words of the line, each a run of syllables (nil: a row of chords with no words).
        var words: [[Cell]]?
        var chords: [(beat: Double, name: String)] = []
        static func == (a: Row, b: Row) -> Bool { a.start == b.start && a.words == b.words && a.chords.map(\.name) == b.chords.map(\.name) }
        func hash(into h: inout Hasher) { h.combine(start); h.combine(words) }
    }

    /// Chord changes, then the lyric lines with the changes they own; the changes left over
    /// between lines become rows of their own.
    static func rows(_ song: Song) -> [Row] {
        var changes: [(beat: Double, name: String, section: String)] = []
        for e in song.events where !e.isNote {
            if changes.last?.name != e.chord { changes.append((e.start, e.chord, e.section)) }
        }
        func section(at beat: Double) -> String? {
            song.events.last { $0.start <= beat + 0.01 }.map { $0.section.components(separatedBy: " · ").first ?? $0.section }
        }
        func chord(at beat: Double) -> String? { changes.last { $0.beat <= beat + 0.01 }?.name }
        let lines = (song.lyrics ?? []).filter { !$0.text.isEmpty }
        var owned = Set<Int>()
        var rows: [Row] = []
        for (li, line) in lines.enumerated() {
            let parts = line.parts ?? [LyricPart(start: line.start, text: line.text)]
            // the line's chords: from a beat before its first syllable (a chord on the pickup), but not
            // while the line before is still sounding, to just after it's sung
            func lead(_ i: Int) -> Double {
                guard i < lines.count else { return .infinity }
                let prevEnd = i > 0 ? lines[i - 1].end : -Double.infinity
                return max(lines[i].start - 1, min(prevEnd, lines[i].start))
            }
            let from = li == 0 ? line.start - 1 : lead(li), to = min(lead(li + 1), line.end + 0.5)
            let mine = changes.indices.filter { changes[$0].beat >= from - 0.01 && changes[$0].beat < to && !owned.contains($0) }
            owned.formUnion(mine)
            var cells = parts.map { Cell(chord: nil, text: $0.text, start: $0.start) }
            for i in mine {
                let c = changes[i]
                let k = cells.lastIndex { $0.start <= c.beat + 0.25 } ?? 0
                cells[k].chord = cells[k].chord.map { $0 + " " + c.name } ?? c.name
            }
            // say which chord the line starts on, even when it carries over from before
            if cells[0].chord == nil, let carried = chord(at: cells[0].start),
               cells.first(where: { $0.chord != nil })?.chord?.split(separator: " ").first.map(String.init) != carried {
                cells[0].chord = carried
            }
            var words: [[Cell]] = []
            var cur: [Cell] = []
            for c in cells {
                cur.append(c)
                if c.text.hasSuffix(" ") { words.append(cur); cur = [] }
            }
            if !cur.isEmpty { words.append(cur) }
            rows.append(Row(start: line.start, section: section(at: line.start), words: words))
        }
        // chords nobody sings over: grouped between the lines
        let free = changes.indices.filter { !owned.contains($0) }
        var group: [Int] = []
        func flushGroup() {
            guard let f = group.first else { return }
            rows.append(Row(start: changes[f].beat, section: section(at: changes[f].beat), words: nil,
                            chords: group.map { (changes[$0].beat, changes[$0].name) }))
            group = []
        }
        for i in free {
            if let last = group.last, lines.contains(where: { $0.start > changes[last].beat && $0.start <= changes[i].beat }) { flushGroup() }
            group.append(i)
        }
        flushGroup()
        rows.sort { $0.start < $1.start }
        // a section heading only where the section changes
        var lastSection: String?
        for i in rows.indices {
            if rows[i].section == lastSection { rows[i].section = nil } else { lastSection = rows[i].section }
        }
        return rows
    }

    var body: some View {
        let rows = Self.rows(song)
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !player.playing)) { ctx in
            let beat = player.beat(at: ctx.date)
            let cur = beat.flatMap { b in rows.lastIndex { $0.start <= b + 0.05 } }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(rows.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 4) {
                                if let s = rows[i].section {
                                    Text(s.uppercased()).font(Theme.font(10, .heavy)).tracking(1.1).foregroundStyle(Theme.textFaint)
                                        .padding(.top, i == 0 ? 0 : 6)
                                }
                                row(rows[i], beat: i == cur ? beat : nil)
                            }
                            .id(i)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: height)
                .onChange(of: cur) { _, c in
                    guard let c else { return }
                    withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(c, anchor: UnitPoint(x: 0, y: 0.3)) }
                }
            }
        }
    }

    @ViewBuilder private func row(_ r: Row, beat: Double?) -> some View {
        let now = beat.flatMap { b in (r.words?.flatMap { $0 }.filter { $0.chord != nil && $0.start <= b + 0.25 }.last?.start) }
        if let words = r.words {
            FlowLayout(spacing: 0, lineSpacing: 6) {
                ForEach(words.indices, id: \.self) { w in
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(words[w].indices, id: \.self) { k in
                            let c = words[w][k]
                            let sung = beat.map { c.start <= $0 + 0.02 } ?? false
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.chord ?? " ")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(c.chord != nil && c.start == now ? Theme.text : Theme.accent)
                                    .padding(.horizontal, c.chord != nil && c.start == now ? 4 : 0)
                                    .background(Capsule().fill(c.chord != nil && c.start == now ? Theme.accent.opacity(0.35) : .clear))
                                    .padding(.trailing, c.chord == nil ? 0 : 6)
                                Text(c.text)
                                    .font(Theme.font(15, beat != nil ? .semibold : .regular))
                                    .foregroundStyle(sung ? Theme.accent : (beat != nil ? Theme.text : Theme.textDim))
                            }
                            .fixedSize()
                        }
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                ForEach(r.chords.indices, id: \.self) { i in
                    let on = beat.map { b in r.chords[i].beat <= b + 0.02 && (i + 1 == r.chords.count || r.chords[i + 1].beat > b + 0.02) } ?? false
                    Text(r.chords[i].name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(on ? Theme.text : Theme.accent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(on ? Theme.accent.opacity(0.35) : Theme.surface2))
                }
                Text("♪").font(Theme.font(13)).foregroundStyle(Theme.textFaint)
            }
        }
    }
}

/// What "Hear Our Version" plays when the song has a transcribed melody: the tune, the chords or
/// both, and which instrument plays the tune. Changing anything stops playback so the next play uses it.
struct MelodyMixControls: View {
    @Bindable var player: ProgressionPlayer
    @State private var sound = MelodyVoice.Sound.chosen

    private enum Mix: String, CaseIterable, Identifiable {
        case both = "Melody + Chords", melody = "Melody Only", chords = "Chords Only"
        var id: String { rawValue }
    }

    var body: some View {
        HStack(spacing: 14) {
            Picker("", selection: Binding<Mix>(
                get: { !player.melodyOn ? .chords : (player.chordsOn ? .both : .melody) },
                set: { m in
                    player.stop()
                    player.melodyOn = m != .chords
                    player.chordsOn = m != .melody
                })) {
                ForEach(Mix.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)
            Picker("Tune on", selection: $sound) {
                ForEach(MelodyVoice.Sound.allCases) { Text($0.name).tag($0) }
            }
            .frame(maxWidth: 200)
            .onChange(of: sound) { _, s in
                player.stop()
                MelodyVoice.Sound.chosen = s
                MelodyVoice.shared.prepare(s)
            }
            Spacer(minLength: 0)
        }
        .font(Theme.font(12))
    }
}
