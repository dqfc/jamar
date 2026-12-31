// The sounds that come with the app, and the songs to start from.
import Foundation

public struct Catalog: Codable, Sendable {
    public struct Sound: Codable, Hashable, Identifiable, Sendable {
        public var name: String, category: String, bank: Int, preset: Int
        public var drums: Bool?
        public var review: [String]?             // what the build script found unusual about it
        public var id: String { name }
    }
    public var font: String
    public var sounds: [Sound]

    public init(contentsOf url: URL) throws { self = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)) }
    public init() { font = InstrumentRef.jamar; sounds = [] }

    public var categories: [String] { sounds.reduce(into: []) { if !$0.contains($1.category) { $0.append($1.category) } } }

    // A sound by name. Falls back to a General MIDI one, should it have been scrapped.
    public func instrument(_ name: String, or program: Int = 81) -> InstrumentRef {
        if let s = sounds.first(where: { $0.name == name }) { return InstrumentRef(font: font, bank: s.bank, preset: s.preset, name: s.name) }
        return InstrumentRef(font: InstrumentRef.generalUser, bank: 0, preset: program, name: name)
    }
}

public enum Templates {
    public static func empty(name: String, catalog: Catalog) -> Project {
        var p = Project(name: name)
        p.tracks = [
            Track(name: "Drums", kind: .drums, color: 0, instrument: .kit),
            Track(name: "Bass", kind: .instrument, color: 1, instrument: catalog.instrument("Saw Bass", or: 38)),
            Track(name: "Lead", kind: .instrument, color: 2, instrument: catalog.instrument("Saw Lead", or: 81)),
        ]
        return p
    }

    // A short song that shows what everything is for.
    public static func demo(catalog: Catalog) -> Project {
        var p = Project(name: "Neon Jam")
        p.tempo = 128
        p.scale = Scale(root: 9, name: "Minor")
        p.loopEnd = 32

        func note(_ start: Double, _ length: Double, _ key: Int, _ velocity: Int = 100) -> Note { Note(start: start, length: length, key: key, velocity: velocity) }
        let chords = [[57, 60, 64, 69], [53, 57, 60, 65], [55, 60, 64, 67], [55, 59, 62, 67]], roots = [33, 29, 36, 31]

        var beat = DrumLoop.all.first { $0.name == "Four on the Floor" }!.pattern()
        var fill = beat
        fill.id = UUID(); fill.name = "Fill"
        fill.notes.removeAll { $0.start >= 3 && $0.key != 36 }
        fill.notes += (0..<8).map { note(3 + Double($0) * 0.125, 0.125, 38, 60 + $0 * 8) }
        beat.name = "Beat"
        var bass = Pattern(name: "Bass", length: 16)
        for (bar, root) in roots.enumerated() {
            for step in 0..<16 where step % 4 != 0 {
                bass.notes.append(note(Double(bar) * 4 + Double(step) * 0.25, 0.22, root + (step % 4 == 3 ? 12 : 0), step % 4 == 2 ? 112 : 92))
            }
        }
        var pad = Pattern(name: "Chords", length: 16), pluck = Pattern(name: "Plucks", length: 16)
        for (bar, chord) in chords.enumerated() {
            pad.notes += chord.map { note(Double(bar) * 4, 3.9, $0, 78) }
            for (i, step) in [0, 3, 6, 8, 11, 14].enumerated() {
                pluck.notes.append(note(Double(bar) * 4 + Double(step) * 0.25, 0.3, chord[[0, 2, 3, 1, 2, 3][i]] + 12, i % 3 == 0 ? 108 : 86))
            }
        }
        let tune: [(Double, Double, Int)] = [
            (0, 0.75, 76), (0.75, 0.75, 74), (1.5, 0.5, 72), (2, 1.5, 69), (3.5, 0.5, 71), (4, 0.75, 72), (4.75, 0.75, 71), (5.5, 0.5, 69), (6, 2, 65),
            (8, 0.75, 67), (8.75, 0.75, 72), (9.5, 0.5, 76), (10, 1.5, 79), (11.5, 0.5, 77), (12, 1.5, 76), (13.5, 0.5, 74), (14, 2, 71),
        ]
        let lead = Pattern(name: "Melody", length: 16, notes: tune.map { note($0.0, $0.1 * 0.95, $0.2) })
        p.patterns = [beat, fill, bass, pad, pluck, lead]

        var drums = Track(name: "Drums", kind: .drums, color: 0, instrument: catalog.instrument("808 Kit").bank == 128 ? catalog.instrument("808 Kit") : .kit)
        drums.clips = [Clip(start: 0, length: 12, pattern: beat.id), Clip(start: 12, length: 4, pattern: fill.id),
                       Clip(start: 16, length: 12, pattern: beat.id), Clip(start: 28, length: 4, pattern: fill.id)]
        var bassTrack = Track(name: "Bass", kind: .instrument, color: 1, instrument: catalog.instrument("Detuned Bass", or: 38))
        bassTrack.volume = 0.7
        bassTrack.effects.filter.on = true; bassTrack.effects.filter.cutoff = 2400
        bassTrack.clips = [Clip(start: 0, length: 32, pattern: bass.id)]
        var padTrack = Track(name: "Pad", kind: .instrument, color: 3, instrument: catalog.instrument("Unison Pad", or: 90))
        padTrack.volume = 0.35
        padTrack.effects.reverb.on = true; padTrack.effects.chorus.on = true
        padTrack.clips = [Clip(start: 0, length: 32, pattern: pad.id)]
        var pluckTrack = Track(name: "Plucks", kind: .instrument, color: 4, instrument: catalog.instrument("Rich Pluck", or: 84))
        pluckTrack.volume = 0.55; pluckTrack.pan = 0.2
        pluckTrack.effects.delay.on = true
        pluckTrack.clips = [Clip(start: 0, length: 32, pattern: pluck.id)]
        var leadTrack = Track(name: "Lead", kind: .instrument, color: 2, instrument: catalog.instrument("Saw Lead"))
        leadTrack.volume = 0.6
        leadTrack.effects.delay.on = true; leadTrack.effects.reverb.on = true; leadTrack.effects.reverb.mix = 0.25
        leadTrack.clips = [Clip(start: 16, length: 16, pattern: lead.id)]
        p.tracks = [drums, bassTrack, padTrack, pluckTrack, leadTrack]
        return p
    }
}
