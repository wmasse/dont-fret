import Foundation

// MARK: - Model

/// A Guitar 101 lesson: a few short pages, some of which listen for the player to do something.
struct Lesson: Identifiable, Hashable {
    var id: String
    var title: String
    var summary: String
    var minutes: Int
    var icon: String
    var pages: [LessonPage]
}

struct LessonPage: Hashable {
    var title: String
    var text: String
    var tips: [String] = []
    /// Show the tips as numbered steps.
    var numbered = false
    var visual: LessonVisual = .none
    /// Something to play for the player ("Hear it").
    var sound: LessonSound? = nil
    /// Something the microphone listens for before the page ticks itself off.
    var check: LessonCheck? = nil
}

/// A spot on the neck: string 0 is low E, 5 is high e; fret 0 is open.
struct FretSpot: Hashable {
    var string: Int
    var fret: Int
    var finger: Int? = nil
    var midi: Int { Theory.openStrings[string] + fret }
}

enum GuitarPart: String, CaseIterable, Hashable {
    case headstock, pegs, nut, neck, frets, body, soundhole, bridge
    var title: String {
        switch self {
        case .headstock: return "Headstock"
        case .pegs: return "Tuning pegs"
        case .nut: return "Nut"
        case .neck: return "Neck"
        case .frets: return "Frets"
        case .body: return "Body"
        case .soundhole: return "Sound hole"
        case .bridge: return "Bridge"
        }
    }
}

enum LessonVisual: Hashable {
    case none
    case symbol(String)
    /// A guitar with its parts labelled.
    case guitar(highlight: GuitarPart?)
    /// A neck seen face-on, high e at the top like TAB, with optional finger spots.
    case neck(spots: [FretSpot], highlight: Int?)
    /// Finger numbers on a fretting hand.
    case fingers
    case chord(String)
    case chordPair(String, String)
    /// TAB in the riff shorthand ("e0 e1 B3", "+" joins notes played together). Empty shows bare lines.
    case tab(String)
    case strum(String)
}

enum LessonSound: Hashable {
    case note(FretSpot)
    case chord(String)
    /// Single notes in the riff shorthand, played in time.
    case tab(String, bpm: Int)
    /// Strum a chord with a strum pattern from the library.
    case strum(chord: String, pattern: String)
}

enum LessonCheck: Hashable {
    /// Any string ringing: checks the microphone hears the guitar.
    case anySound
    /// These single notes, one after another.
    case notes([FretSpot])
    /// These chords, one after another.
    case chords([String])
    /// This many strums.
    case strums(Int)
    /// This open string (0 = low E) tuned to standard pitch.
    case inTune(Int)
}

// MARK: - Content

extension Lesson {
    static func named(_ id: String) -> Lesson? { all.first { $0.id == id } }

    private static func spot(_ s: Int, _ f: Int, _ finger: Int? = nil) -> FretSpot { FretSpot(string: s, fret: f, finger: finger) }

    private static func openString(_ s: Int) -> LessonPage {
        let names = ["Low E", "A", "D", "G", "B", "High e"]
        let inText = ["low E", "A", "D", "G", "B", "high e"][s]
        let number = 6 - s
        let where_ = ["the thickest string, nearest your face", "the second-thickest", "third from the top",
                      "third from the bottom", "the second-thinnest", "the thinnest string, nearest the floor"][s]
        return LessonPage(
            title: "\(names[s]): string \(number)",
            text: "Pluck the \(inText) string open, without pressing anything. It's \(where_). Let it ring until the app ticks it off.",
            tips: s == 0 ? ["Hit only one string: push the pick through it and stop just before the next one."] :
                s == 5 ? ["The high e is the easiest one to hit by accident when strumming. Here, aim for it on its own."] : [],
            visual: .neck(spots: [spot(s, 0)], highlight: s),
            sound: .note(spot(s, 0)),
            check: .notes([spot(s, 0)]))
    }

    private static func tunePage(_ s: Int) -> LessonPage {
        let name = Theory.stringLabels[s]
        return LessonPage(
            title: "Tune the \(name) string (\(6 - s))",
            text: "Pluck the \(name) string and let it ring. Follow it up to its peg, then turn the peg slowly until the dot sits in the green middle and stays there. Pluck again whenever the sound fades.",
            tips: s == 0 ? ["Not sure which way to turn? Try a small turn and watch whether the dot moves the right way."] : [],
            visual: .neck(spots: [spot(s, 0)], highlight: s),
            sound: .note(spot(s, 0)),
            check: .inTune(s))
    }

    static let all: [Lesson] = [
        Lesson(id: "meet", title: "Meet your guitar", summary: "The parts of a guitar, the six strings, and how to hold it and the pick.", minutes: 6, icon: "guitars.fill", pages: [
            LessonPage(title: "Welcome to guitar!",
                       text: "These lessons take you from never having held a guitar to playing your first songs. Each one is a few short steps. When a step asks you to play something, Don't Fret listens through your Mac's microphone and ticks it off once it hears it.\n\nTake your time. There's no score and nothing to fail.",
                       tips: ["Sit somewhere quiet with your guitar on your lap and your Mac in front of you."],
                       visual: .symbol("guitars.fill")),
            LessonPage(title: "The parts of a guitar",
                       text: "The headstock at the end holds the tuning pegs, which tighten or loosen each string. The strings run over the nut, along the neck and across the body to the bridge, where they're held down. You strum over the sound hole (or the pickups on an electric guitar).",
                       visual: .guitar(highlight: nil)),
            LessonPage(title: "Frets",
                       text: "The metal strips across the neck are frets. The spaces between them are numbered from the headstock end: the space between the nut and the first strip is fret 1, the next one is fret 2, and so on.\n\n\"Play the 3rd fret\" means press the string down in that third space. A string played without pressing anything is an open string, written as 0.",
                       tips: ["The dots on the neck sit at frets 3, 5, 7, 9 and 12. They help you find your place."],
                       visual: .guitar(highlight: .frets)),
            LessonPage(title: "The six strings",
                       text: "From thickest to thinnest the strings are E, A, D, G, B and E. The thick one is called low E and the thin one high e (often written with a small e).\n\nThey're also numbered from the thin side: high e is string 1 and low E is string 6. To remember the order, try: Eddie Ate Dynamite, Good Bye Eddie.",
                       tips: ["\"Low\" and \"high\" mean how they sound, not where they sit. When you hold the guitar, the low E is on top, nearest your face."],
                       visual: .neck(spots: [], highlight: nil),
                       sound: .tab("E0 A0 D0 G0 B0 e0", bpm: 100)),
            LessonPage(title: "How to hold it",
                       text: "Sit on a chair without arms, back straight. Rest the dip in the guitar's body on your right leg, with the neck pointing left and slightly up. The back of the guitar rests against your stomach.\n\nLay your right forearm over the top edge of the body so your hand hangs over the strings by the sound hole. Your left hand holds the neck, thumb on the back.",
                       tips: ["Don't tilt the guitar back to see the strings. Lean your head a little instead.",
                              "Keep your shoulders loose. Tension makes everything harder.",
                              "Left-handed? Swap every left and right in these lessons. Turn on Left-handed in Settings to flip the chord diagrams."],
                       visual: .symbol("chair.fill")),
            LessonPage(title: "Holding a pick",
                       text: "Curl your index finger and lay the pick flat on the side of its last joint, pointing at the strings. Put your thumb on top so only a few millimetres of the tip show.\n\nGrip it firmly enough that it doesn't spin, loosely enough that it can bend a little. No pick? Your thumb works fine for now.",
                       tips: ["Thin or medium picks (around 0.5–0.7 mm) are easiest for strumming."],
                       visual: .symbol("hand.point.up.left.fill")),
            LessonPage(title: "Make some noise",
                       text: "Let's check your Mac can hear you. Pluck any string and let it ring.",
                       tips: ["Nothing happening? Check that Don't Fret is allowed to use the microphone in System Settings → Privacy & Security → Microphone. In a noisy room, run Settings → Calibrate."],
                       visual: .neck(spots: [], highlight: nil),
                       check: .anySound),
        ]),

        Lesson(id: "tuning", title: "Tuning your guitar", summary: "Find each string's peg and tune all six with the needle.", minutes: 8, icon: "tuningfork", pages: [
            LessonPage(title: "Tune first, every time",
                       text: "Strings slowly drift out of tune, especially on a new guitar. Out of tune, even a perfect chord sounds wrong, so tune up every time you pick the guitar up.\n\nThe first time takes a few minutes. Soon it takes one.",
                       tips: ["New strings stretch, so expect to retune often during their first week."],
                       visual: .symbol("tuningfork")),
            LessonPage(title: "Which peg is which",
                       text: "Each string winds around its own tuning peg on the headstock. To find a string's peg, follow the string with your finger from the nut to the peg it wraps around.\n\nDo this before you turn anything, so you never tighten the wrong string.",
                       visual: .guitar(highlight: .pegs)),
            LessonPage(title: "Tighter is higher",
                       text: "Tightening a string raises its note and loosening lowers it. Keep the string ringing while you turn the peg slowly, a little at a time, and listen to the note slide.\n\nWhich way tightens depends on the guitar, so let your ears and the needle tell you.",
                       tips: ["A quarter turn changes the note a lot. Go slowly.",
                              "If you go past the note, loosen it below and tune back up. Strings stay in tune better when you finish by tightening."],
                       visual: .symbol("arrow.up.arrow.down.circle")),
            LessonPage(title: "Reading the needle",
                       text: "In the next steps a meter shows how close each string is. Dot on the left means too low, so tighten. Dot on the right means too high, so loosen. When the dot sits in the green middle and stays there, that string is done.",
                       visual: .symbol("speedometer")),
            tunePage(0), tunePage(1), tunePage(2), tunePage(3), tunePage(4), tunePage(5),
            LessonPage(title: "All in tune",
                       text: "Your guitar is in tune. Tuning one string can pull the others slightly, so it's worth a quick second pass once you're used to it.\n\nThe Tuner in the sidebar does the same job any time, and it shows which string it hears.",
                       visual: .neck(spots: (0..<6).map { spot($0, 0) }, highlight: nil),
                       sound: .tab("E0 A0 D0 G0 B0 e0", bpm: 100)),
        ]),

        Lesson(id: "open-strings", title: "Your first notes", summary: "Pick each open string on its own and learn its name.", minutes: 5, icon: "waveform", pages: [
            LessonPage(title: "Picking one string",
                       text: "Now you'll play each string on its own. Rest the side of your picking hand lightly near the bridge and make a small down-stroke: push the pick through one string and stop before you reach the next.\n\nSmall movements are the secret. The pick only needs to travel a centimetre or so.",
                       tips: ["Watch your picking hand for now. Your fretting hand can rest."],
                       visual: .neck(spots: [], highlight: 0)),
            openString(0), openString(1), openString(2), openString(3), openString(4), openString(5),
            LessonPage(title: "All six, in order",
                       text: "You've played every string. Now play them in order from thick to thin, slowly, and say each name out loud as you go: E, A, D, G, B, e. Saying the names is how they stick.",
                       tips: ["Next on your path is Open-String Stomp, a riff that uses only open strings."],
                       visual: .neck(spots: (0..<6).map { spot($0, 0) }, highlight: nil),
                       sound: .tab("E0 A0 D0 G0 B0 e0", bpm: 90),
                       check: .notes((0..<6).map { spot($0, 0) })),
        ]),

        Lesson(id: "fretting", title: "Fretting a note", summary: "Finger numbers, where to press and your first fretted notes.", minutes: 6, icon: "hand.raised.fingers.spread.fill", pages: [
            LessonPage(title: "Finger numbers",
                       text: "Guitar music numbers the fingers of your fretting hand: index is 1, middle 2, ring 3 and little finger 4. The thumb is T.\n\nChord diagrams, TAB and these lessons all use these numbers, so it's worth learning them now.",
                       visual: .fingers),
            LessonPage(title: "Where to press",
                       text: "Press the string with the very tip of your finger, just behind the fret wire: close to the metal strip on the headstock side, not on top of it. That spot needs the least pressure and gives the cleanest note.\n\nYour thumb rests on the back of the neck, roughly behind your middle finger.",
                       tips: ["Keep the nails on your fretting hand short, or they'll stop the string going down.",
                              "Fingertips feel sore for the first week or two. That's normal, and they toughen up quickly."],
                       visual: .neck(spots: [spot(4, 1, 1)], highlight: 4)),
            LessonPage(title: "Your first fretted note: C",
                       text: "Put finger 1 on the B string (string 2) at fret 1 and pluck just that string. This note is C.",
                       tips: ["Buzzing? Press a little harder, or move your fingertip closer to the fret wire.",
                              "Sounds dull? Another part of a finger is touching the string. Arch your finger so only the tip touches."],
                       visual: .neck(spots: [spot(4, 1, 1)], highlight: 4),
                       sound: .note(spot(4, 1)),
                       check: .notes([spot(4, 1)])),
            LessonPage(title: "Finger 3: D",
                       text: "Now finger 3 (ring finger) on the same string at fret 3. This note is D.\n\nWhy finger 3? One finger per fret: finger 1 looks after fret 1, finger 3 looks after fret 3. Your hand stays still and your fingers do the moving.",
                       visual: .neck(spots: [spot(4, 3, 3)], highlight: 4),
                       sound: .note(spot(4, 3)),
                       check: .notes([spot(4, 3)])),
            LessonPage(title: "Over to high e: F",
                       text: "Move to the thinnest string, high e, and press fret 1 with finger 1. This note is F.",
                       visual: .neck(spots: [spot(5, 1, 1)], highlight: 5),
                       sound: .note(spot(5, 1)),
                       check: .notes([spot(5, 1)])),
            LessonPage(title: "And G",
                       text: "High e, fret 3, finger 3. This note is G. With these four notes and the open strings you can already play your first melody.",
                       visual: .neck(spots: [spot(5, 3, 3)], highlight: 5),
                       sound: .note(spot(5, 3)),
                       check: .notes([spot(5, 3)])),
            LessonPage(title: "One finger per fret",
                       text: "Your hand works best when each finger looks after its own fret. Try frets 1, 2, 3 and 4 on the low E string, using fingers 1, 2, 3 and 4. Leave each finger down as you add the next.\n\nThe Spider Walk, next on your path, takes this across every string. It's the warm-up guitar teachers give everyone.",
                       tips: ["Your little finger will feel weak and clumsy. Everyone's does at first."],
                       visual: .neck(spots: [spot(0, 1, 1), spot(0, 2, 2), spot(0, 3, 3), spot(0, 4, 4)], highlight: 0),
                       sound: .tab("E1 E2 E3 E4", bpm: 70),
                       check: .notes([spot(0, 1), spot(0, 2), spot(0, 3), spot(0, 4)])),
        ]),

        Lesson(id: "tab", title: "Reading TAB", summary: "How riffs and melodies are written down for guitar.", minutes: 5, icon: "text.alignleft", pages: [
            LessonPage(title: "What is TAB?",
                       text: "TAB (short for tablature) is how most guitar music is written. Instead of musical notes it tells you two things: which string to play and which fret to press.\n\nIt's quick to learn and you'll use it for every riff, melody and solo in Don't Fret.",
                       visual: .tab("e0 e1 e3 B3 B1")),
            LessonPage(title: "Six lines, six strings",
                       text: "The six lines are the six strings. The top line is the thin high e and the bottom line is the thick low E.\n\nThat's upside down from how the strings sit when you play, and it confuses everyone at first. Picture the guitar lying face-up on your lap: the thin string is the one furthest from you, at the top.",
                       visual: .tab("")),
            LessonPage(title: "Numbers are frets",
                       text: "A number on a line is the fret to press on that string. 0 means play it open. Read from left to right, one note after another.\n\nThis one says: B string fret 1, B string fret 3, open high e, then high e fret 1. Play it!",
                       visual: .tab("B1 B3 e0 e1"),
                       sound: .tab("B1 B3 e0 e1", bpm: 80),
                       check: .notes([spot(4, 1), spot(4, 3), spot(5, 0), spot(5, 1)])),
            LessonPage(title: "Stacked numbers",
                       text: "Numbers stacked straight above each other are played at the same time. Riffs use this for power chords and double stops. For now, single notes are all you need.",
                       visual: .tab("E0+A2+D2 r G0+D2")),
            LessonPage(title: "Hearing the rhythm",
                       text: "TAB shows which notes to play, but not always how long each one lasts. In Don't Fret the notes are spaced by their length, and every riff has a Listen button. Hear it first, then play it.\n\nNext on your path: Ode to Joy, written in TAB.",
                       visual: .tab("e0 e0 e1 e3 e3 e1 e0 B3"),
                       sound: .tab("e0 e0 e1 e3 e3 e1 e0 B3", bpm: 90)),
        ]),

        Lesson(id: "chord-diagrams", title: "Reading chord diagrams", summary: "Dots, Xs and Os, and your first two chords: Em and Am.", minutes: 7, icon: "square.grid.3x3.fill", pages: [
            LessonPage(title: "What's a chord?",
                       text: "A chord is several notes played together. You hold a shape with your fretting hand and strum across the strings with the other.\n\nLearn about eight chord shapes and you can play hundreds of songs.",
                       visual: .symbol("music.quarternote.3"),
                       sound: .chord("G")),
            LessonPage(title: "Reading a diagram",
                       text: "A chord diagram is the neck standing upright, facing you. The vertical lines are strings: thick low E on the left, thin high e on the right. The horizontal lines are frets, and the thick bar at the top is the nut.\n\nEach dot is where a finger goes, and the number in the dot is which finger to use.",
                       visual: .chord("Em")),
            LessonPage(title: "X and O",
                       text: "Above the nut, O means play that string open and X means don't play it. This D chord has an X on the two thickest strings, so you strum only the four thinnest.",
                       visual: .chord("D"),
                       sound: .chord("D")),
            LessonPage(title: "Your first chord: E minor",
                       text: "Em (say \"E minor\") needs only two fingers. Put finger 2 on the A string at fret 2, and finger 3 on the D string at fret 2, right beside it. All six strings ring, so strum from the thickest to the thinnest.",
                       tips: ["Press with your fingertips and keep your fingers arched, so they don't touch the open strings next to them."],
                       visual: .chord("Em"),
                       sound: .chord("Em")),
            LessonPage(title: "Check every string",
                       text: "Hold the Em shape and pluck the strings one at a time, thick to thin. Each one should ring clearly. If one buzzes or sounds dull, fix that finger before you go on.",
                       visual: .chord("Em"),
                       check: .notes([spot(0, 0), spot(1, 2), spot(2, 2), spot(3, 0), spot(4, 0), spot(5, 0)])),
            LessonPage(title: "Strum it",
                       text: "Now strum all six strings in one smooth down-stroke and let the chord ring.",
                       visual: .chord("Em"),
                       sound: .chord("Em"),
                       check: .chords(["Em"])),
            LessonPage(title: "Em's best friend: A minor",
                       text: "Am uses the same two-finger shape as Em, moved over by one string, plus finger 1. Finger 2 goes on the D string at fret 2, finger 3 on the G string at fret 2 and finger 1 on the B string at fret 1.\n\nThe low E has an X, so start your strum from the A string.",
                       visual: .chordPair("Em", "Am"),
                       sound: .chord("Am"),
                       check: .chords(["Am"])),
        ]),

        Lesson(id: "clean-chords", title: "Fixing buzzes", summary: "Why a chord buzzes or a string goes dead, and how to fix it.", minutes: 5, icon: "wrench.and.screwdriver.fill", pages: [
            LessonPage(title: "Every beginner's chords buzz",
                       text: "When a chord doesn't sound right it's nearly always one of three things: a buzz, a dead string or a wrong note. Each one has a quick fix.\n\nThe Chord Trainer also tells you which string sounds quiet when it hears one.",
                       visual: .symbol("waveform.badge.exclamationmark")),
            LessonPage(title: "A buzz",
                       text: "A buzz means the string isn't held down firmly against the fret. Move your fingertip right up behind the fret wire, where far less pressure is needed.\n\nSqueeze gently between your thumb and fingers, like a clothes peg, not a death grip.",
                       visual: .neck(spots: [spot(2, 2, 2)], highlight: 2)),
            LessonPage(title: "A dead string",
                       text: "A dull thunk instead of a note means a finger is touching that string. Come up onto your fingertips, with your knuckles bent as if you're holding a small ball. Your palm shouldn't touch the underside of the neck.",
                       visual: .chord("Am")),
            LessonPage(title: "A wrong note",
                       text: "If the chord just sounds wrong, a finger is on the wrong string or fret. Check the diagram string by string, then pluck each string of the chord in turn and fix the first one that sounds off.",
                       visual: .chord("Am")),
            LessonPage(title: "Sore fingers",
                       text: "Fingertips hurt for the first couple of weeks. Practise little and often, 10 to 15 minutes at a time, and stop if it's ever a sharp pain. Within a few weeks hard skin (calluses) forms and it stops hurting.",
                       visual: .symbol("bandage.fill")),
            LessonPage(title: "Try it: a clean Am",
                       text: "Hold Am and pluck each string from the A string to the high e. Every one should ring. Then strum the whole chord.",
                       visual: .chord("Am"),
                       check: .notes([spot(1, 0), spot(2, 2), spot(3, 2), spot(4, 1), spot(5, 0)])),
        ]),

        Lesson(id: "strumming", title: "Strumming basics", summary: "Hold the pick, brush the strings and keep a steady beat.", minutes: 6, icon: "arrow.up.arrow.down", pages: [
            LessonPage(title: "Where and how to strum",
                       text: "Strum over the sound hole (or between the pickups on an electric). Move from your wrist and forearm together, like flicking water off your hand, not from your shoulder.\n\nAngle the pick slightly downwards so it glides over the strings instead of catching on them.",
                       visual: .symbol("hand.wave.fill")),
            LessonPage(title: "The down-strum",
                       text: "Brush down through the strings in one quick movement, from the thickest string the chord uses to the thinnest. They should all sound at once, not one by one like a harp. Then lift your hand back up past the strings.",
                       visual: .strum("downs"),
                       sound: .strum(chord: "Em", pattern: "downs")),
            LessonPage(title: "Count it",
                       text: "Music is counted in beats, usually four in a bar: 1, 2, 3, 4. Steady down-strums put one strum on every beat.\n\nCount out loud while you play. It feels silly, but it's the best thing you can do for your timing.",
                       visual: .strum("downs")),
            LessonPage(title: "Four even strums",
                       text: "Hold Em and strum four times, evenly, counting 1, 2, 3, 4.",
                       visual: .chord("Em"),
                       check: .strums(4)),
            LessonPage(title: "Steady beats fast",
                       text: "A metronome clicks the beat for you. The Strum Trainer and every song in Don't Fret have one. Start slow: steady and slow is worth more than fast and messy. Speed up once it feels easy.",
                       visual: .symbol("metronome.fill")),
            LessonPage(title: "Up-strums come later",
                       text: "Later you'll add up-strums between the beats: down on the numbers, up on the \"and\"s. Your hand swings down and up all the time like a pendulum, touching the strings or not. That one idea is behind every strumming pattern.",
                       visual: .strum("eighths"),
                       sound: .strum(chord: "Em", pattern: "eighths")),
        ]),

        Lesson(id: "first-song", title: "Playing a song", summary: "How songs work in Don't Fret: Wait Mode, Play Along, tempo and stars.", minutes: 5, icon: "play.circle.fill", pages: [
            LessonPage(title: "Songs in Don't Fret",
                       text: "A song shows its chords as cards that move along in time with the music, with the shape for each chord. You strum, the app listens, and every chord you get right lights up.",
                       visual: .symbol("music.note.list")),
            LessonPage(title: "Wait Mode: no rush",
                       text: "In Wait Mode the song stops on each chord until you play it. There's no clock to beat, so it's the best way to learn any new song. Start every new song here.",
                       visual: .symbol("hourglass")),
            LessonPage(title: "Play Along",
                       text: "In Play Along the song keeps going whether you're ready or not, and you score for every chord you hit in time. Hit 60% of the chords for one star, 80% for two and 95% for three.",
                       visual: .symbol("gamecontroller.fill")),
            LessonPage(title: "Slow it down",
                       text: "On a song's page, the tempo control slows the whole song down. Brand New players start at 70% speed, and you can go slower still. Playing it right slowly beats playing it wrong at full speed.\n\nPress Space to pause at any time.",
                       visual: .symbol("tortoise.fill")),
            LessonPage(title: "Your first song",
                       text: "First Steps: Em to Am is four strums of Em, then four of Am, round and round at a gentle 66 beats a minute. Open it, pick Wait Mode and press play.\n\nForget about stars for now. Getting to the end is the win.",
                       visual: .chordPair("Em", "Am"),
                       sound: .strum(chord: "Em", pattern: "downs")),
        ]),

        Lesson(id: "changing", title: "Changing chords", summary: "The tricks that make switching between chords quick and clean.", minutes: 6, icon: "arrow.left.arrow.right", pages: [
            LessonPage(title: "Why changes are hard",
                       text: "Holding one chord is the easy part. Moving between chords in time with the music is what takes practice. Here are the tricks guitar teachers use.",
                       visual: .chordPair("Em", "Am")),
            LessonPage(title: "Move all your fingers together",
                       text: "Don't place your fingers one at a time. Picture the whole shape, lift your fingers just off the strings and land them together.\n\nFrom Em to Am, fingers 2 and 3 keep their shape and move over one string, then finger 1 drops on.",
                       visual: .chordPair("Em", "Am")),
            LessonPage(title: "Keep an anchor",
                       text: "When two chords share a finger spot, leave that finger down as you change. It's an anchor that guides the rest of your hand.\n\nC and Am share two: finger 1 on the B string and finger 2 on the D string. Only finger 3 moves.",
                       visual: .chordPair("C", "Am")),
            LessonPage(title: "Look ahead",
                       text: "Start moving to the next chord a moment early, on the last beat of the one you're on. It's fine if that last strum is a bit messy or hits open strings. Keeping the beat going matters more than a perfect chord.",
                       visual: .symbol("forward.fill")),
            LessonPage(title: "Try it: Em to Am",
                       text: "Play Em, then Am, then Em, then Am. Take as long as you need on each one. The app listens for each chord.",
                       visual: .chordPair("Em", "Am"),
                       check: .chords(["Em", "Am", "Em", "Am"])),
            LessonPage(title: "One-Minute Changes",
                       text: "The best practice trick for changes: pick two chords and count how many times you can switch between them cleanly in one minute. Try to beat your score tomorrow.\n\nDon't Fret's 1-Minute Changes does the counting for you. It's the next step on your path.",
                       visual: .symbol("stopwatch.fill")),
        ]),

        Lesson(id: "e-and-a", title: "E and A", summary: "E is Em plus one finger. A is three fingers in a row.", minutes: 6, icon: "hand.point.up.left.fill", pages: [
            LessonPage(title: "E major: Em plus one finger",
                       text: "You already know most of E. Hold Em, then add finger 1 on the G string at fret 1. That's E major, brighter and happier than E minor. All six strings ring.",
                       visual: .chordPair("Em", "E"),
                       sound: .chord("E")),
            LessonPage(title: "Check E",
                       text: "Hold E and pluck each string from thick to thin. Every one should ring clearly.",
                       tips: ["If the open B string is dull, finger 1 is leaning on it. Come up onto its tip."],
                       visual: .chord("E"),
                       check: .notes([spot(0, 0), spot(1, 2), spot(2, 2), spot(3, 1), spot(4, 0), spot(5, 0)])),
            LessonPage(title: "Strum E",
                       text: "Now strum all six strings and let E ring.",
                       visual: .chord("E"),
                       sound: .chord("E"),
                       check: .chords(["E"])),
            LessonPage(title: "A major: three in a row",
                       text: "A puts three fingers side by side at fret 2: finger 1 on the D string, finger 2 on the G string and finger 3 on the B string. The low E has an X, so start your strum on the A string.",
                       tips: ["Three fingers in one fret is a squeeze. Angle them a little, so finger 3 sits slightly behind the others.",
                              "Check the high e under your fingers still rings."],
                       visual: .chord("A"),
                       sound: .chord("A")),
            LessonPage(title: "Check A",
                       text: "Hold A and pluck each string from the A string to the high e.",
                       visual: .chord("A"),
                       check: .notes([spot(1, 0), spot(2, 2), spot(3, 2), spot(4, 2), spot(5, 0)])),
            LessonPage(title: "E to A and back",
                       text: "Switch between E and A. Your hand stays at the same spot on the neck; only your fingers move. Take as long as you need on each change.",
                       visual: .chordPair("E", "A"),
                       check: .chords(["E", "A", "E", "A"])),
        ]),

        Lesson(id: "d-chord", title: "The D chord", summary: "A small triangle on the thinnest strings, strummed on four strings.", minutes: 5, icon: "triangle.fill", pages: [
            LessonPage(title: "A little triangle",
                       text: "D sits on the three thinnest strings and makes a small triangle: finger 1 on the G string at fret 2, finger 3 on the B string at fret 3 and finger 2 on the high e at fret 2.",
                       visual: .chord("D"),
                       sound: .chord("D")),
            LessonPage(title: "Only four strings",
                       text: "The two thickest strings have an X. Start your strum on the open D string and play just the four thinnest.\n\nMissing the top two strings takes practice. Aim your pick at the D string and keep the strum short.",
                       tips: ["If the low strings sneak in, D sounds muddy. That's normal for the first few days."],
                       visual: .chord("D")),
            LessonPage(title: "Check D",
                       text: "Hold D and pluck the four strings from the D string to the high e.",
                       tips: ["If the high e is quiet, arch finger 3 so it isn't leaning on it."],
                       visual: .chord("D"),
                       check: .notes([spot(2, 0), spot(3, 2), spot(4, 3), spot(5, 2)])),
            LessonPage(title: "Strum D",
                       text: "Strum the four thinnest strings and let D ring.",
                       visual: .chord("D"),
                       sound: .chord("D"),
                       check: .chords(["D"])),
            LessonPage(title: "A to D",
                       text: "A and D go together in hundreds of songs. Picture the D triangle before you move, lift all three fingers and land them together.",
                       visual: .chordPair("A", "D"),
                       check: .chords(["A", "D", "A", "D"])),
        ]),

        Lesson(id: "g-and-c", title: "G and C", summary: "Two stretchier shapes, an easy G to start with, and the G to C change.", minutes: 7, icon: "hand.raised.fingers.spread.fill", pages: [
            LessonPage(title: "G: the big one",
                       text: "G uses all six strings. Finger 2 on the low E at fret 3, finger 1 on the A string at fret 2 and finger 3 on the high e at fret 3. The middle three strings ring open.",
                       visual: .chord("G"),
                       sound: .chord("G")),
            LessonPage(title: "Too much of a stretch? Easy G",
                       text: "Start with easy G if the full shape hurts: just finger 3 on the high e at fret 3, and strum the four thinnest strings. It's the same chord with fewer notes, and Don't Fret hears it as G.\n\nMove to the full shape once your fingers are ready.",
                       visual: .neck(spots: [spot(2, 0), spot(3, 0), spot(4, 0), spot(5, 3, 3)], highlight: nil),
                       sound: .tab("D0+G0+B0+e3", bpm: 60),
                       check: .chords(["G"])),
            LessonPage(title: "Check the full G",
                       text: "If you're trying the full shape, pluck each string from thick to thin. Using easy G for now? Skip this step.",
                       visual: .chord("G"),
                       check: .notes([spot(0, 3), spot(1, 2), spot(2, 0), spot(3, 0), spot(4, 0), spot(5, 3)])),
            LessonPage(title: "C: a staircase",
                       text: "C climbs like a staircase: finger 3 on the A string at fret 3, finger 2 on the D string at fret 2 and finger 1 on the B string at fret 1. The low E has an X.",
                       tips: ["Keep finger 1 arched, so the open high e under it can ring.", "C and Am share fingers 1 and 2. Try switching between them."],
                       visual: .chord("C"),
                       sound: .chord("C")),
            LessonPage(title: "Check C",
                       text: "Hold C and pluck each string from the A string to the high e.",
                       visual: .chord("C"),
                       check: .notes([spot(1, 3), spot(2, 2), spot(3, 0), spot(4, 1), spot(5, 0)])),
            LessonPage(title: "G to C",
                       text: "This is the hardest change so far, so go slowly. Lift all your fingers, picture the C staircase and land them together.\n\nWith easy G it's simpler: finger 3 moves from the high e to the A string, and fingers 1 and 2 drop on.",
                       visual: .chordPair("G", "C"),
                       check: .chords(["G", "C", "G", "C"])),
        ]),

        Lesson(id: "updown", title: "Down-up strumming", summary: "Up-strums between the beats, and the pendulum that never stops.", minutes: 6, icon: "arrow.up.arrow.down.circle.fill", pages: [
            LessonPage(title: "The pendulum",
                       text: "Your strumming hand swings down and up in a steady rhythm, like a pendulum. Down-strums land on the beats (1, 2, 3, 4) and up-strums land halfway between them, on the \"and\".\n\nCount it out loud: 1 and 2 and 3 and 4 and.",
                       visual: .strum("eighths"),
                       sound: .strum(chord: "Em", pattern: "eighths")),
            LessonPage(title: "The up-strum",
                       text: "On the way up, brush just the thinnest three or four strings. Up-strums are lighter than down-strums. Let the pick tilt slightly so it glides back up rather than digging in.",
                       visual: .symbol("arrow.up")),
            LessonPage(title: "Eight even strums",
                       text: "Hold Em and strum down, up, down, up… eight times, evenly, counting 1 and 2 and 3 and 4 and.",
                       visual: .chord("Em"),
                       check: .strums(8)),
            LessonPage(title: "Never stop the pendulum",
                       text: "The secret behind every strumming pattern: your hand never stops swinging. To leave a strum out, keep the movement going and just miss the strings.\n\nThis is the Campfire pattern, with two missed strums. You'll meet it on the Beginner path.",
                       visual: .strum("campfire"),
                       sound: .strum(chord: "G", pattern: "campfire")),
            LessonPage(title: "Slow and steady",
                       text: "Next on your path is the Strum Trainer. It shows each strum as an arrow and listens to whether you strum down or up. Start slow, keep the beat even, and speed up only when it feels easy.",
                       visual: .symbol("metronome.fill")),
        ]),

        Lesson(id: "routine", title: "Practise like a pro", summary: "A 15-minute daily routine and the habits that make progress fast.", minutes: 4, icon: "calendar", pages: [
            LessonPage(title: "Little and often",
                       text: "Fifteen minutes every day beats two hours once a week. Your hands keep learning between sessions, so daily practice adds up fast. Your daily goal and streak on the Home page are there to help.",
                       visual: .symbol("calendar")),
            LessonPage(title: "A 15-minute routine",
                       text: "When you're not sure what to practise, do this:",
                       tips: ["Tune up (1 minute).",
                              "Warm up with the Spider Walk (2 minutes).",
                              "Chord Trainer on your newest chords (4 minutes).",
                              "1-Minute Changes on your hardest pair (2 minutes).",
                              "Play a song you enjoy (6 minutes)."],
                       numbered: true,
                       visual: .symbol("list.number")),
            LessonPage(title: "Slow is fast",
                       text: "Practise at a speed where you can get it right. Whatever you repeat becomes habit, mistakes included. Wait Mode and the tempo slider are there so you never have to rush.",
                       visual: .symbol("tortoise.fill")),
            LessonPage(title: "Where to go next",
                       text: "You know the basics now: open strings, fretted notes, TAB, chord diagrams, strumming and changes. From here, learn new chords one at a time and play songs you love.\n\nWhen the Brand New path feels easy, switch to Beginner in Settings for your next path.",
                       visual: .symbol("sparkles")),
        ]),
    ]
}
