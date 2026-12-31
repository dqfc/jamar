// The tools of the piano roll's menu. Each changes the given notes and leaves the others alone.
import Foundation

public enum NoteTools {
    public static func snap(_ beat: Double, _ grid: Double) -> Double { grid > 0 ? (beat / grid).rounded() * grid : beat }
    public static func snapDown(_ beat: Double, _ grid: Double) -> Double { grid > 0 ? (beat / grid + 1e-6).rounded(.down) * grid : beat }

    static func change(_ notes: inout [Note], _ ids: Set<UUID>, _ body: (inout Note) -> Void) {
        for i in notes.indices where ids.contains(notes[i].id) { body(&notes[i]) }
    }

    public static func quantize(_ notes: inout [Note], _ ids: Set<UUID>, grid: Double) {
        change(&notes, ids) { $0.start = max(0, snap($0.start, grid)); $0.length = max(grid, snap($0.length, grid)) }
    }

    // Moves everything together, and only as far as all of it fits.
    public static func move(_ notes: inout [Note], _ ids: Set<UUID>, beats: Double, keys: Int, length: Double) {
        let chosen = notes.filter { ids.contains($0.id) }
        guard let first = chosen.map(\.start).min(), let last = chosen.map(\.start).max(),
              let low = chosen.map(\.key).min(), let high = chosen.map(\.key).max() else { return }
        let b = max(-first, min(beats, max(0, length - 0.0625 - last))), k = max(-low, min(keys, 127 - high))
        change(&notes, ids) { $0.start += b; $0.key += k }
    }

    public static func humanize(_ notes: inout [Note], _ ids: Set<UUID>, time: Double = 0.02, velocity: Int = 12) {
        change(&notes, ids) {
            $0.start = max(0, $0.start + .random(in: -time...time))
            $0.velocity = min(127, max(1, $0.velocity + .random(in: -velocity...velocity)))
        }
    }

    // Every note lasts until the next one starts.
    public static func legato(_ notes: inout [Note], _ ids: Set<UUID>, end: Double) {
        let starts = Array(Set(notes.filter { ids.contains($0.id) }.map(\.start))).sorted()
        change(&notes, ids) { note in
            let next = starts.first { $0 > note.start + 1e-6 } ?? end
            note.length = max(0.0625, next - note.start)
        }
    }

    // Cuts long notes into pieces, for rolls and stutters.
    public static func chop(_ notes: inout [Note], _ ids: Set<UUID>, grid: Double) -> Set<UUID> {
        guard grid > 0 else { return ids }
        var out: [Note] = [], made: Set<UUID> = []
        for note in notes {
            guard ids.contains(note.id), note.length > grid + 1e-6 else {
                out.append(note)
                if ids.contains(note.id) { made.insert(note.id) }
                continue
            }
            var at = note.start
            while at < note.end - 1e-6 {
                let piece = Note(start: at, length: min(grid, note.end - at), key: note.key, velocity: note.velocity)
                out.append(piece); made.insert(piece.id)
                at += grid
            }
        }
        notes = out
        return made
    }

    // Plays chords from the lowest note up, one after the other.
    public static func strum(_ notes: inout [Note], _ ids: Set<UUID>, step: Double = 0.03) {
        let groups = Dictionary(grouping: notes.filter { ids.contains($0.id) }) { ($0.start * 1000).rounded() }
        for group in groups.values {
            for (i, n) in group.sorted(by: { $0.key < $1.key }).enumerated() {
                change(&notes, [n.id]) { $0.start += Double(i) * step; $0.length = max(0.05, $0.length - Double(i) * step) }
            }
        }
    }

    public static let chords: [(name: String, keys: [Int])] = [
        ("Single note", [0]), ("Major", [0, 4, 7]), ("Minor", [0, 3, 7]), ("Sus2", [0, 2, 7]), ("Sus4", [0, 5, 7]), ("Major 7", [0, 4, 7, 11]),
        ("Minor 7", [0, 3, 7, 10]), ("Dominant 7", [0, 4, 7, 10]), ("Diminished", [0, 3, 6]), ("Augmented", [0, 4, 8]),
        ("Minor 9", [0, 3, 7, 10, 14]), ("Power chord", [0, 7, 12]), ("Octave", [0, 12]),
    ]
}

public func noteName(_ key: Int) -> String {
    ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"][((key % 12) + 12) % 12] + String(key / 12 - 1)
}
public func isBlackKey(_ key: Int) -> Bool { [1, 3, 6, 8, 10].contains(((key % 12) + 12) % 12) }
