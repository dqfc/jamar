// Famous breaks and stock beats, as notes for a General MIDI drum kit. Nothing
// is sampled: they are written out, so every hit can be changed.
import Foundation

public struct DrumLoop: Identifiable, Sendable {
    public var id: String { name }
    public let name: String, group: String, tempo: Double
    let bars: [[(key: Int, steps: String)]]

    // Each character is a sixteenth: X loud, x normal, o quiet (a ghost note), . nothing.
    static let velocity: [Character: Int] = ["X": 122, "x": 100, "o": 52]

    public var length: Double { Double(bars.count) * 4 }

    public func pattern() -> Pattern {
        var notes: [Note] = []
        for (bar, rows) in bars.enumerated() {
            for row in rows {
                // Bars with triplets are written with 12 or 24 steps.
                let step = 4.0 / Double(row.steps.count)
                for (i, c) in row.steps.enumerated() {
                    if let v = Self.velocity[c] {
                        notes.append(Note(start: Double(bar) * 4 + Double(i) * step, length: min(0.25, step), key: row.key, velocity: v))
                    }
                }
            }
        }
        return Pattern(name: name, length: length, notes: notes.sorted { ($0.start, $0.key) < ($1.start, $1.key) })
    }

    static let kick = 36, stick = 37, snare = 38, clap = 39, closed = 42, pedal = 44, open = 46, crash = 49, ride = 51, tambourine = 54, cowbell = 56, shaker = 70
}

extension DrumLoop {
    public static let all: [DrumLoop] = [
        // --- the classics ---
        DrumLoop(name: "Amen Break", group: "Classic breaks", tempo: 137, bars: [amenA, amenA, [
            (ride, "x.x.x.x.x.x.x.x."), (snare, "....X..o.o....X."), (kick, "x.x.......x....."),
        ], [
            (ride, "x.x.x.x.x...x.x."), (crash, "..........x....."), (snare, ".o..X..o.o....X."), (kick, "..xx......x....."),
        ]]),
        DrumLoop(name: "Funky Drummer", group: "Classic breaks", tempo: 101, bars: [[
            (closed, "xoxoxox.xoxoxo.x"), (open, ".......x......x."), (snare, "....X..o.o.oX..o"), (kick, "x.x...x...x..x.."),
        ]]),
        DrumLoop(name: "Levee Break", group: "Classic breaks", tempo: 71, bars: [[
            (closed, "X.x.X.x.X.x.X.x."), (snare, "....X.......X..."), (kick, "xx.....x..xx...."),
        ]]),
        DrumLoop(name: "Billie Beat", group: "Classic breaks", tempo: 117, bars: [[
            (closed, "x.x.x.x.x.x.x.x."), (snare, "....X.......X..."), (kick, "X.......X......."),
        ]]),
        DrumLoop(name: "Stomp Stomp Clap", group: "Classic breaks", tempo: 81, bars: [[
            (kick, "X.X.....X.X....."), (clap, "....X.......X..."), (snare, "....x.......x..."),
        ]]),
        // --- by style ---
        DrumLoop(name: "Four on the Floor", group: "Dance", tempo: 128, bars: [[
            (kick, "X...X...X...X..."), (clap, "....x.......x..."), (closed, "x.o.x.o.x.o.x.o."), (open, "..x...x...x...x."),
        ]]),
        DrumLoop(name: "Techno", group: "Dance", tempo: 134, bars: [[
            (kick, "X...X...X...X..."), (closed, "ooxoooxoooxoooxo"), (clap, "....x.......x..."), (stick, "...o..o....o..o."),
        ]]),
        DrumLoop(name: "Hardstyle", group: "Dance", tempo: 150, bars: [[
            (kick, "X...X...X...X..."), (open, "..X...X...X...X."), (clap, "....X.......X..."), (closed, "x.xxx.xxx.xxx.xx"),
        ]]),
        DrumLoop(name: "Two-Step Garage", group: "Dance", tempo: 132, bars: [[
            (kick, "X.........x....."), (snare, "....X.......X..o"), (closed, "x.xx.xx.x.xx.xx."), (open, "..x...........x."),
        ]]),
        DrumLoop(name: "Drum & Bass", group: "Dance", tempo: 174, bars: [[
            (kick, "X.........x....."), (snare, "....X..o.o..X..."), (closed, "x.x.x.x.x.x.x.x."), (shaker, "oxoxoxoxoxoxoxox"),
        ]]),
        DrumLoop(name: "Dubstep Half-Time", group: "Dance", tempo: 140, bars: [[
            (kick, "X.........x....."), (snare, "........X......."), (closed, "x..x..x.x..x..x."),
        ], [
            (kick, "X.....x...x....."), (snare, "........X......."), (closed, "x..x..x.x.xxxxxx"),
        ]]),
        DrumLoop(name: "Breakbeat", group: "Dance", tempo: 130, bars: [[
            (kick, "X..x......x..x.."), (snare, "....X..o.o..X..."), (closed, "x.x.x.x.x.x.x.x."),
        ]]),
        DrumLoop(name: "Boom Bap", group: "Hip-hop", tempo: 90, bars: [[
            (kick, "X......x..x....."), (snare, "....X.......X..."), (closed, "x.x.x.x.x.x.x.x."),
        ], [
            (kick, "X......x..xx...."), (snare, "....X.......X..o"), (closed, "x.x.x.x.x.x.x..."), (open, "..............x."),
        ]]),
        DrumLoop(name: "Trap", group: "Hip-hop", tempo: 142, bars: [[
            (kick, "X.....x...x....."), (snare, "........X......."), (clap, "........x......."), (closed, "x.x.x.x.x.x.x.x."),
        ], [
            (kick, "X..x......x..x.."), (snare, "........X......."), (clap, "........x......."), (closed, "x...x...x...xxxxxxxx....x...x..."),
        ]]),
        DrumLoop(name: "Phonk", group: "Hip-hop", tempo: 140, bars: [[
            (kick, "X..x..x...x..x.."), (clap, "....X.......X..."), (closed, "x.x.x.x.x.x.x.x."), (cowbell, "x..x..x.x..x..x."),
        ]]),
        DrumLoop(name: "Lo-fi", group: "Hip-hop", tempo: 78, bars: [[
            (kick, "x......o.x......"), (stick, "....x.......x..."), (closed, "x.o.x.o.x.o.x.oo"),
        ]]),
        DrumLoop(name: "Reggaeton", group: "World", tempo: 95, bars: [[
            (kick, "X...X...X...X..."), (snare, "...x..x....x..x."), (closed, "x.x.x.x.x.x.x.x."),
        ]]),
        DrumLoop(name: "Bossa Nova", group: "World", tempo: 126, bars: [[
            (kick, "x..xx..xx..xx..x"), (stick, "x..x..x...x..x.."), (closed, "xoxoxoxoxoxoxoxo"),
        ]]),
        DrumLoop(name: "Rock", group: "Rock & more", tempo: 120, bars: [[
            (kick, "X.......X.x....."), (snare, "....X.......X..."), (closed, "X.x.X.x.X.x.X.x."),
        ]]),
        DrumLoop(name: "Punk", group: "Rock & more", tempo: 180, bars: [[
            (kick, "X...X.X.X...X.X."), (snare, "..X...X...X...X."), (closed, "x.x.x.x.x.x.x.x."),
        ]]),
        DrumLoop(name: "Swing", group: "Rock & more", tempo: 140, bars: [[
            (ride, "X..x.xX..x.x"), (pedal, "...x.....x.."), (kick, "o..o..o..o.."),
        ]]),
    ]

    private static let amenA: [(key: Int, steps: String)] = [
        (ride, "x.x.x.x.x.x.x.x."), (snare, "....X..o.o..X..o"), (kick, "x.x.......xx...."),
    ]
}

public enum Drums {
    // The rows of the step sequencer, from the bottom.
    public static let rows: [(key: Int, name: String)] = [
        (36, "Kick"), (35, "Kick 2"), (38, "Snare"), (40, "Snare 2"), (39, "Clap"), (37, "Rimshot"), (42, "Closed Hat"), (44, "Pedal Hat"),
        (46, "Open Hat"), (41, "Low Tom"), (45, "Mid Tom"), (48, "High Tom"), (49, "Crash"), (51, "Ride"), (54, "Tambourine"), (56, "Cowbell"),
        (63, "Conga"), (70, "Shaker"), (75, "Claves"),
    ]
    static let others: [Int: String] = [
        43: "Floor Tom", 47: "Mid Tom 2", 50: "High Tom 2", 52: "China", 53: "Ride Bell", 55: "Splash", 57: "Crash 2", 58: "Vibraslap", 59: "Ride 2",
        60: "High Bongo", 61: "Low Bongo", 62: "Mute Conga", 64: "Low Conga", 65: "High Timbale", 66: "Low Timbale", 67: "High Agogo", 68: "Low Agogo",
        69: "Cabasa", 71: "Whistle", 72: "Long Whistle", 73: "Guiro", 74: "Long Guiro", 76: "High Block", 77: "Low Block", 80: "Mute Triangle", 81: "Triangle",
    ]
    public static func name(_ key: Int) -> String { rows.first { $0.key == key }?.name ?? others[key] ?? noteName(key) }
}
