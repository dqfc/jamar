// The song model: everything that is saved in a .jamar file.
//
//   Project
//    |- tracks      an instrument or audio, its mixer settings and effects
//    |   '- clips   where on the timeline a pattern or a recording plays
//    '- patterns    notes; several clips can play the same pattern
//
// All of it is plain values, so a copy is a snapshot. Undo relies on that.
import Foundation

public struct Note: Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var start: Double                     // in beats, from the start of the pattern
    public var length: Double
    public var key: Int                          // 0...127, 60 is middle C
    public var velocity: Int                     // 1...127
    public var end: Double { start + length }

    public init(start: Double, length: Double, key: Int, velocity: Int = 100) {
        self.start = start; self.length = length; self.key = key; self.velocity = velocity
    }
}

// Notes are most of a file, so each is stored as four numbers.
extension Note: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        start = max(0, try c.decode(Double.self))
        length = max(0.001, try c.decode(Double.self))
        key = min(127, max(0, try c.decode(Int.self)))
        velocity = min(127, max(1, try c.decode(Int.self)))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode((start * 1e6).rounded() / 1e6)
        try c.encode((length * 1e6).rounded() / 1e6)
        try c.encode(key)
        try c.encode(velocity)
    }
}

public struct Pattern: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var length: Double                    // in beats; the clip repeats it after that
    public var notes: [Note] = []

    public init(name: String, length: Double = 4, notes: [Note] = []) {
        self.name = name; self.length = length; self.notes = notes
    }
}

public struct Clip: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var start: Double                     // in beats
    public var length: Double
    public var offset: Double = 0                // beats that were cut off at the front
    public var pattern: UUID?                    // either this...
    public var audio: AudioRef?                  // ...or this
    public var gain: Double = 1
    public var end: Double { start + length }

    public init(start: Double, length: Double, pattern: UUID) { self.start = start; self.length = length; self.pattern = pattern }
    public init(start: Double, length: Double, audio: AudioRef) { self.start = start; self.length = length; self.audio = audio }
}

public struct AudioRef: Codable, Hashable, Sendable {
    public var file: String                      // in the audio folder of the project
    public var name: String
    public var seconds: Double
    public init(file: String, name: String, seconds: Double) { self.file = file; self.name = name; self.seconds = seconds }
}

public struct InstrumentRef: Codable, Hashable, Sendable {
    public var font: String                      // file name of the SoundFont, without .sf2
    public var bank: Int
    public var preset: Int
    public var name: String
    public init(font: String, bank: Int, preset: Int, name: String) { self.font = font; self.bank = bank; self.preset = preset; self.name = name }

    public static let generalUser = "GeneralUser-GS"
    public static let jamar = "Jamar Sounds"
    public static let piano = InstrumentRef(font: generalUser, bank: 0, preset: 0, name: "Grand Piano")
    public static let kit = InstrumentRef(font: generalUser, bank: 128, preset: 0, name: "Standard Kit")
}

public struct Effects: Codable, Hashable, Sendable {
    public struct EQ: Codable, Hashable, Sendable { public var on = false, low = 0.0, mid = 0.0, high = 0.0 }
    public struct Filter: Codable, Hashable, Sendable {
        public enum Mode: Int, Codable, CaseIterable, Sendable { case low, high, band }
        public var on = false, mode = Mode.low, cutoff = 2000.0, resonance = 0.3
    }
    public struct Drive: Codable, Hashable, Sendable { public var on = false, amount = 0.35, tone = 0.7, mix = 1.0 }
    public struct Comp: Codable, Hashable, Sendable { public var on = false, threshold = -18.0, ratio = 4.0, gain = 3.0 }
    public struct Chorus: Codable, Hashable, Sendable { public var on = false, rate = 0.6, depth = 0.5, mix = 0.5 }
    public struct Delay: Codable, Hashable, Sendable { public var on = false, beats = 0.75, feedback = 0.4, mix = 0.3 }
    public struct Reverb: Codable, Hashable, Sendable { public var on = false, size = 0.6, damp = 0.4, mix = 0.3 }

    public var eq = EQ(), filter = Filter(), drive = Drive(), comp = Comp(), chorus = Chorus(), delay = Delay(), reverb = Reverb()
    public init() {}
    public var count: Int { [eq.on, filter.on, drive.on, comp.on, chorus.on, delay.on, reverb.on].filter { $0 }.count }
}

public struct Track: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case instrument, drums, audio }
    public var id = UUID()
    public var name: String
    public var kind: Kind
    public var color: Int
    public var instrument: InstrumentRef?
    public var volume = 0.8                      // 0...1.25
    public var pan = 0.0                         // -1...1
    public var mute = false
    public var solo = false
    public var effects = Effects()
    public var clips: [Clip] = []

    public init(name: String, kind: Kind, color: Int, instrument: InstrumentRef? = nil) {
        self.name = name; self.kind = kind; self.color = color; self.instrument = instrument
    }
}

public struct Scale: Codable, Hashable, Sendable {
    public var root = 0                          // 0 is C
    public var name = "None"
    public init(root: Int = 0, name: String = "None") { self.root = root; self.name = name }

    public static let all: [(name: String, steps: [Int])] = [
        ("None", Array(0..<12)), ("Major", [0, 2, 4, 5, 7, 9, 11]), ("Minor", [0, 2, 3, 5, 7, 8, 10]),
        ("Harmonic Minor", [0, 2, 3, 5, 7, 8, 11]), ("Dorian", [0, 2, 3, 5, 7, 9, 10]), ("Phrygian", [0, 1, 3, 5, 7, 8, 10]),
        ("Mixolydian", [0, 2, 4, 5, 7, 9, 10]), ("Major Pentatonic", [0, 2, 4, 7, 9]), ("Minor Pentatonic", [0, 3, 5, 7, 10]),
        ("Blues", [0, 3, 5, 6, 7, 10]),
    ]
    public var steps: [Int] { Self.all.first { $0.name == name }?.steps ?? Array(0..<12) }
    public func contains(_ key: Int) -> Bool { steps.contains(((key - root) % 12 + 12) % 12) }
}

public struct Project: Codable, Hashable, Sendable {
    public static let formatVersion = 1
    public static let maxTracks = 32             // the engine has one more, for trying out sounds

    public var version = Self.formatVersion
    public var name: String
    public var tempo = 128.0
    public var beatsPerBar = 4
    public var swing = 0.0                       // 0...1
    public var masterVolume = 0.8
    public var scale = Scale()
    public var loopOn = false
    public var loopStart = 0.0
    public var loopEnd = 16.0
    public var tracks: [Track] = []
    public var patterns: [Pattern] = []

    public init(name: String) { self.name = name }

    public func pattern(_ id: UUID?) -> Pattern? { id.flatMap { id in patterns.first { $0.id == id } } }
    // Where the last clip ends.
    public var end: Double { tracks.flatMap(\.clips).map(\.end).max() ?? 0 }
    public func bars(_ beats: Double) -> Double { (beats / Double(beatsPerBar)).rounded(.up) * Double(beatsPerBar) }

    // How often a pattern is used; editing one that is used twice changes both places.
    public func uses(of pattern: UUID) -> Int { tracks.reduce(0) { $0 + $1.clips.filter { $0.pattern == pattern }.count } }

    // Removes what nothing refers to any more.
    public mutating func tidy() {
        let used = Set(tracks.flatMap(\.clips).compactMap(\.pattern))
        patterns.removeAll { !used.contains($0.id) }
    }

    // Makes sense of whatever a file contained.
    public mutating func sanitize() {
        func fix(_ v: inout Double, _ range: ClosedRange<Double>, _ other: Double) { v = v.isFinite ? min(range.upperBound, max(range.lowerBound, v)) : other }
        fix(&tempo, 20...400, 120); fix(&swing, 0...1, 0); fix(&masterVolume, 0...1.25, 0.8)
        fix(&loopStart, 0...100_000, 0); fix(&loopEnd, 0...100_000, 16)
        beatsPerBar = min(16, max(1, beatsPerBar))
        tracks = Array(tracks.prefix(Self.maxTracks))
        for p in patterns.indices { fix(&patterns[p].length, 0.25...4096, 4) }
        let known = Set(patterns.map(\.id))
        for t in tracks.indices {
            fix(&tracks[t].volume, 0...1.25, 0.8); fix(&tracks[t].pan, -1...1, 0)
            for c in tracks[t].clips.indices {
                fix(&tracks[t].clips[c].start, 0...100_000, 0); fix(&tracks[t].clips[c].length, 0.0625...100_000, 4)
                fix(&tracks[t].clips[c].offset, 0...100_000, 0); fix(&tracks[t].clips[c].gain, 0...4, 1)
            }
            tracks[t].clips.removeAll { $0.audio == nil && !($0.pattern.map(known.contains) ?? false) }
        }
    }
}

// What the sequencer plays: the clips unrolled into single notes.
public struct FlatNote: Equatable, Sendable {
    public var track: Int, start: Double, length: Double, key: Int, velocity: Int
}

extension Project {
    // Swing makes every second sixteenth come late, by up to a third of a sixteenth's pair.
    func swung(_ beat: Double) -> Double {
        guard swing > 0 else { return beat }
        let pair = (beat / 0.5).rounded(.down) * 0.5, inside = (beat - pair) / 0.5
        let middle = 0.5 + swing / 6
        return pair + 0.5 * (inside < 0.5 ? inside / 0.5 * middle : middle + (inside - 0.5) / 0.5 * (1 - middle))
    }

    public func flatNotes(of clip: Clip, track: Int = 0) -> [FlatNote] {
        guard let pattern = pattern(clip.pattern), pattern.length > 0, !pattern.notes.isEmpty else { return [] }
        var out: [FlatNote] = []
        // The first repetition may lie partly before the clip.
        var origin = clip.start - clip.offset.truncatingRemainder(dividingBy: pattern.length)
        while origin < clip.end - 1e-9 {
            for n in pattern.notes where n.start < pattern.length - 1e-9 {
                let start = origin + n.start
                guard start >= clip.start - 1e-9, start < clip.end - 1e-9 else { continue }
                let from = swung(start), to = swung(min(start + n.length, clip.end))
                out.append(FlatNote(track: track, start: from, length: max(0.01, to - from), key: n.key, velocity: n.velocity))
            }
            origin += pattern.length
        }
        return out
    }

    public func flatNotes() -> [FlatNote] {
        tracks.enumerated().flatMap { index, track in track.clips.flatMap { flatNotes(of: $0, track: index) } }
    }

    // Whether a track is heard, with the solo buttons taken into account.
    public func isHeard(_ track: Track) -> Bool { track.solo || (!track.mute && !tracks.contains { $0.solo }) }
}
