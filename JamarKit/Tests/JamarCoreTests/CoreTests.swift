import Foundation
import Testing
@testable import JamarCore

// The sounds in the repository; the app has the same files in its bundle.
let soundFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Jamar/Resources/Sounds")

final class TestSounds: SoundSource, @unchecked Sendable {
    let fonts: [String: SoundFont]
    var samples: [String: AudioSample] = [:]
    static let shared = TestSounds()
    init() {
        fonts = Dictionary(uniqueKeysWithValues: ["Jamar Sounds", "GeneralUser-GS"].map { ($0, SoundFont(url: soundFolder.appendingPathComponent($0 + ".sf2"))!) })
    }
    func font(named name: String) -> SoundFont? { fonts[name] }
    func audio(named file: String) -> AudioSample? { samples[file] }
}
let catalog = try! Catalog(contentsOf: soundFolder.appendingPathComponent("jamar-sounds.json"))

func temporary(_ name: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + name) }

func render(_ engine: Engine, _ seconds: Double) -> (l: [Float], r: [Float]) {
    let n = Int(seconds * engine.sampleRate)
    var l = [Float](repeating: 0, count: n), r = l
    l.withUnsafeMutableBufferPointer { l in r.withUnsafeMutableBufferPointer { r in
        // Odd sizes, as an audio device might ask for.
        var at = 0
        while at < n { let c = min(at % 2 == 0 ? 471 : 512, n - at); engine.render(l.baseAddress! + at, r.baseAddress! + at, c); at += c }
    } }
    return (l, r)
}
func peak(_ x: some Sequence<Float>) -> Float { x.reduce(0) { max($0, abs($1)) } }

func song(_ notes: [Note], instrument: InstrumentRef = .piano, length: Double = 4, clip: Double? = nil) -> Project {
    var p = Project(name: "Test")
    p.tempo = 120
    let pattern = Pattern(name: "P", length: length, notes: notes)
    p.patterns = [pattern]
    var t = Track(name: "T", kind: .instrument, color: 0, instrument: instrument)
    t.clips = [Clip(start: 0, length: clip ?? length, pattern: pattern.id)]
    p.tracks = [t]
    return p
}

@Suite struct EngineTests {
    let sounds = TestSounds.shared

    // A tuned kick rings out however short its note is, and the next one cuts it off instead of piling up.
    @Test(arguments: catalog.sounds.filter { $0.category == "Kicks" }.map(\.name)) func kicks(_ name: String) {
        func play(_ notes: [Note]) -> [Float] {
            let e = Engine(sampleRate: 48000)
            e.update(song(notes, instrument: catalog.instrument(name)), sounds: sounds)
            e.play(from: 0)
            return render(e, 1).l
        }
        let one = play([Note(start: 0, length: 0.05, key: 55)])
        #expect(peak(one[9600..<14400]) > 0.1)                                  // 200 to 300 ms
        let late = play([Note(start: 0.5, length: 0.05, key: 55)])
        let both = play([Note(start: 0, length: 0.05, key: 55), Note(start: 0.5, length: 0.05, key: 55)])
        #expect(peak(zip(both[14400..<24000], late[14400..<24000]).map { $0 - $1 }) < 0.02)
    }

    @Test func notesStartOnTime() {
        let e = Engine(sampleRate: 48000)
        e.update(song([Note(start: 1, length: 0.5, key: 36)], instrument: .kit), sounds: sounds)
        e.play(from: 0)
        let (l, r) = render(e, 1)
        let first = l.indices.first { abs(l[$0]) + abs(r[$0]) > 0.003 }!
        #expect((24000...24300).contains(first), "started at \(first)")
    }

    @Test func stopsAtTheEndAndGoesQuiet() {
        let e = Engine(sampleRate: 48000)
        e.update(song([Note(start: 0, length: 3.9, key: 60)]), sounds: sounds)
        e.play(from: 0)
        _ = render(e, 1.9)
        #expect(e.isPlaying)
        _ = render(e, 4)
        #expect(!e.isPlaying)
        #expect(e.voices == 0)
        #expect(peak(render(e, 0.2).l) < 0.001)
    }

    @Test func loopsWithoutHangingNotes() {
        let e = Engine(sampleRate: 48000)
        var p = song([Note(start: 0, length: 4, key: 60), Note(start: 3.99, length: 4, key: 64)])
        p.loopOn = true; p.loopEnd = 2
        e.update(p, sounds: sounds)
        e.play(from: 0)
        for _ in 0..<20 { _ = render(e, 0.33); #expect(e.position < 2 && e.voices < 24) }
        #expect(e.isPlaying)
        e.stop()
        _ = render(e, 3)
        #expect(e.voices == 0)
    }

    @Test func seekingAndEditingWhilePlaying() {
        let e = Engine(sampleRate: 48000)
        var p = song((0..<64).map { Note(start: Double($0) / 4, length: 0.3, key: 48 + $0 % 24) }, length: 16)
        e.update(p, sounds: sounds)
        e.play(from: 0)
        for i in 0..<30 {
            _ = render(e, 0.05)
            p.patterns[0].notes.removeLast()
            p.tracks[0].instrument = i % 2 == 0 ? .kit : .piano
            e.update(p, sounds: sounds)
            if i % 7 == 0 { e.seek(to: Double(i % 5)) }
        }
        e.stop()
        _ = render(e, 4)
        #expect(e.voices == 0)
    }

    @Test func countInIsSilentForTheSong() {
        let e = Engine(sampleRate: 48000)
        e.update(song([Note(start: 0, length: 1, key: 60)]), sounds: sounds)
        e.play(from: 0, countIn: 4)
        _ = render(e, 1.9)
        #expect(e.position < 0 && e.voices == 0)
        _ = render(e, 0.2)
        #expect(e.position > 0 && e.voices > 0)
    }

    @Test func neverClips() {
        let e = Engine(sampleRate: 44100)
        var p = song((0..<20).map { Note(start: 0, length: 4, key: 40 + $0 * 2, velocity: 127) }, instrument: catalog.instrument("Saw Lead"))
        p.tracks[0].volume = 1.25; p.masterVolume = 1.25
        p.tracks[0].effects.drive.on = true
        e.update(p, sounds: sounds)
        e.play(from: 0)
        let top = peak(render(e, 2).l)
        #expect(top > 0.5 && top <= 0.971)
    }

    @Test func effectsStayFiniteAndChangeTheSound() {
        let base = song([Note(start: 0, length: 1, key: 57)], instrument: catalog.instrument("Saw Lead"))
        func out(_ change: (inout Effects) -> Void) -> [Float] {
            var p = base
            change(&p.tracks[0].effects)
            let e = Engine(sampleRate: 48000)
            e.update(p, sounds: sounds); e.play(from: 0)
            return render(e, 1.5).l
        }
        let dry = out { _ in }
        let changes: [(String, (inout Effects) -> Void)] = [
            ("eq", { $0.eq.on = true; $0.eq.low = 12; $0.eq.high = -18 }), ("low", { $0.filter.on = true; $0.filter.cutoff = 300; $0.filter.resonance = 1 }),
            ("high", { $0.filter.on = true; $0.filter.mode = .high; $0.filter.cutoff = 20000 }), ("drive", { $0.drive.on = true; $0.drive.amount = 1 }),
            ("comp", { $0.comp.on = true; $0.comp.threshold = -40 }), ("chorus", { $0.chorus.on = true; $0.chorus.depth = 1 }),
            ("delay", { $0.delay.on = true; $0.delay.feedback = 0.95 }), ("reverb", { $0.reverb.on = true; $0.reverb.size = 1; $0.reverb.mix = 1 }),
        ]
        for (name, change) in changes {
            let wet = out(change)
            #expect(wet.allSatisfy { $0.isFinite && abs($0) <= 1 }, "\(name)")
            #expect(zip(wet, dry).contains { abs($0 - $1) > 0.01 }, "\(name) does nothing")
        }
    }

    @Test func muteAndSolo() {
        var p = song([Note(start: 0, length: 4, key: 60)])
        p.tracks.append(p.tracks[0]); p.tracks[1].id = UUID()
        func level() -> Float {
            let e = Engine(sampleRate: 48000)
            e.update(p, sounds: sounds); e.play(from: 0)
            _ = render(e, 0.5)
            return e.meter(0).left
        }
        #expect(level() > 0.01)
        p.tracks[1].solo = true
        #expect(level() == 0)
        p.tracks[0].solo = true
        #expect(level() > 0.01)
    }

    @Test func audioClipsPlayWhereTheyAre() {
        let tone = (0..<48000).map { sin(Float($0) * 0.05) * 0.5 }
        let sounds = TestSounds()
        sounds.samples["a.wav"] = AudioSample(left: tone, right: nil, frames: tone.count, rate: 48000)
        var p = Project(name: "Audio"); p.tempo = 60
        var t = Track(name: "A", kind: .audio, color: 0)
        t.clips = [Clip(start: 0.5, length: 0.25, audio: AudioRef(file: "a.wav", name: "a", seconds: 1))]
        p.tracks = [t]
        let e = Engine(sampleRate: 48000)
        e.update(p, sounds: sounds); e.play(from: 0)
        let l = render(e, 1).l
        #expect(peak(l[0..<23900]) == 0)
        #expect(peak(l[25000..<35000]) > 0.2)
        #expect(peak(l[36200..<47000]) < 0.001)
    }

    @Test func everyBundledSoundPlaysInTune() {
        for sound in catalog.sounds where sound.drums != true {
            let e = Engine(sampleRate: 44100)
            e.update(song([Note(start: 0, length: 2, key: 57)], instrument: catalog.instrument(sound.name)), sounds: sounds)
            e.play(from: 0)
            let (l, r) = render(e, 1.2)
            #expect(peak(l) > 0.02 && peak(r) > 0.02, "\(sound.name) is too quiet: \(peak(l))")
            guard sound.review == nil else { continue }
            // The sound should repeat about as well after one or two periods of 220 Hz as after any other time.
            let x = Array(l[8000..<24000])
            func alike(_ lag: Int) -> Float { var s: Float = 0; for i in 0..<12000 { s += x[i] * x[i + lag] }; return s }
            let best = (150..<1000).map(alike).max()!, right = (Array(195...206) + Array(390...412) + Array(780...824)).map(alike).max()!
            #expect(right > best * 0.8, "\(sound.name) is out of tune")
        }
    }

    @Test func generalUserPresetsAllLoad() {
        let font = sounds.fonts["GeneralUser-GS"]!
        #expect(font.presets.count > 250)
        #expect(font.presets.contains { $0.isDrums })
        let e = Engine(sampleRate: 44100)
        var silent: [String] = []
        for p in font.presets {
            e.setInstrument(InstrumentRef(font: font.name, bank: p.bank, preset: p.number, name: p.name), on: 0, sounds: sounds)
            e.update(Project(name: ""), sounds: sounds)
            e.setInstrument(InstrumentRef(font: font.name, bank: p.bank, preset: p.number, name: p.name), on: Engine.previewTrack, sounds: sounds)
            e.noteOn(p.isDrums ? 38 : 60, track: Engine.previewTrack)
            if peak(render(e, 0.3).l) < 0.001 { silent.append(p.name) }
        }
        #expect(silent.count < 10, "\(silent)")
    }

    @Test func brokenSoundFontsAreRefusedNotFatal() throws {
        let good = try Data(contentsOf: soundFolder.appendingPathComponent("Jamar Sounds.sf2"))
        // Only the part with the tables is interesting.
        let tables = good.range(of: Data("pdta".utf8), options: .backwards)!.lowerBound
        var random = SystemRandomNumberGenerator()
        for round in 0..<40 {
            var bad = good
            if round % 4 == 0 { bad = good.prefix(Int.random(in: 100..<good.count)) }
            else { for _ in 0..<30 { bad[Int.random(in: tables..<good.count, using: &random)] = UInt8.random(in: 0...255) } }
            let url = temporary("bad.sf2")
            defer { try? FileManager.default.removeItem(at: url) }
            try bad.write(to: url)
            guard let font = SoundFont(url: url) else { continue }
            let sounds = OneFont(font), e = Engine(sampleRate: 44100)
            for p in font.presets.prefix(8) {
                e.setInstrument(InstrumentRef(font: "x", bank: p.bank, preset: p.number, name: ""), on: 0, sounds: sounds)
                for k in stride(from: 0, to: 127, by: 12) { e.noteOn(k, track: 0) }
                _ = render(e, 0.05)
            }
        }
    }
}

final class OneFont: SoundSource {
    let font: SoundFont
    init(_ font: SoundFont) { self.font = font }
    func font(named name: String) -> SoundFont? { font }
    func audio(named file: String) -> AudioSample? { nil }
}

@Suite struct FileTests {
    @Test func projectSurvivesSaving() throws {
        let url = temporary("a.jamar")
        defer { try? FileManager.default.removeItem(at: url) }
        var p = Templates.demo(catalog: catalog)
        p.name = "Ünïcode 🎹"
        try JamarFile(project: p, audio: ["x.wav": Data([1, 2, 3])], fonts: ["F.sf2": Data(repeating: 7, count: 1000)]).write(to: url)
        let back = try JamarFile(contentsOf: url)
        #expect(back.project.name == p.name)
        #expect(back.project.tracks == p.tracks)
        #expect(back.project.flatNotes() == p.flatNotes())
        #expect(back.audio["x.wav"] == Data([1, 2, 3]) && back.fonts["F.sf2"]?.count == 1000)
        try JamarFile(project: p).write(to: url)                 // over the old one
        #expect(try JamarFile(contentsOf: url).audio.isEmpty)
    }

    @Test func badFilesAreRefused() throws {
        let url = temporary("b.jamar")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("hello, this is not a project at all".utf8).write(to: url)
        #expect(throws: JamarError.notJamar) { try JamarFile(contentsOf: url) }
        try JamarFile(project: Templates.demo(catalog: catalog)).write(to: url)
        let good = try Data(contentsOf: url)
        for cut in [30, good.count / 2, good.count - 1] {
            try good.prefix(cut).write(to: url)
            #expect(throws: JamarError.self) { try JamarFile(contentsOf: url) }
        }
        var flipped = good; flipped[200] ^= 0xFF
        try flipped.write(to: url)
        #expect(throws: JamarError.damaged) { try JamarFile(contentsOf: url) }
        try ZipStore.write([("project.json", Data(#"{"version":99}"#.utf8))], to: url)
        #expect(throws: JamarError.tooNew) { try JamarFile(contentsOf: url) }
    }

    @Test func midiImport() throws {
        // Tempo 100, then C4 and E4 for a beat each on a program 5 channel, with running status.
        let track: [UInt8] = [0, 0xFF, 0x51, 3, 0x09, 0x27, 0xC0, 0, 0xC0, 5, 0, 0x90, 60, 100, 96, 60, 0, 0, 64, 90, 96, 64, 0, 0, 0xFF, 0x2F, 0]
        let bytes = Array("MThd".utf8) + [0, 0, 0, 6, 0, 0, 0, 1, 0, 96] + Array("MTrk".utf8) + [0, 0, 0, UInt8(track.count)] + track
        let p = try MIDIFile.project(from: Data(bytes), name: "M")
        #expect(abs(p.tempo - 100) < 0.01)
        #expect(p.tracks.count == 1 && p.tracks[0].instrument?.preset == 5)
        #expect(p.patterns[0].notes.map(\.key) == [60, 64] && p.patterns[0].notes.map(\.start) == [0, 1] && p.patterns[0].notes[0].length == 1)
        for cut in 1..<bytes.count { _ = try? MIDIFile.project(from: Data(bytes.prefix(cut)), name: "") }
    }
}

@Suite struct ExportTests {
    @Test func mp3AndWav() throws {
        let p = Templates.demo(catalog: catalog)
        for format in ExportOptions.Format.allCases {
            let folder = ProcessInfo.processInfo.environment["JAMAR_KEEP"].map { URL(fileURLWithPath: $0) }
            let url = folder?.appendingPathComponent("demo.\(format.rawValue.lowercased())") ?? temporary("demo.\(format.rawValue)")
            defer { if folder == nil { try? FileManager.default.removeItem(at: url) } }
            var o = ExportOptions(); o.format = format; o.normalize = format == .mp3; o.artist = "Tester"
            var last = 0.0
            let finished = try Exporter.export(p, sounds: TestSounds.shared, to: url, options: o) { now in
                #expect(now >= last - 1e-9)
                last = now
                return true
            }
            #expect(finished)
            let data = try Data(contentsOf: url), seconds = 32 * 60 / 128.0
            #expect(data.prefix(3) == Data((format == .mp3 ? "ID3" : "RIF").utf8))
            #expect(Double(data.count) > seconds * (format == .mp3 ? 40000 : 264600))
        }
    }

    @Test func cancelling() throws {
        let url = temporary("c.mp3")
        #expect(try !Exporter.export(Templates.demo(catalog: catalog), sounds: TestSounds.shared, to: url) { $0 < 0.3 })
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Suite struct ModelTests {
    @Test func clipsRepeatAndCutTheirPattern() {
        var p = song([Note(start: 0, length: 1, key: 60), Note(start: 3, length: 2, key: 62)], clip: 7)
        #expect(p.flatNotes().map(\.start) == [0, 3, 4])
        p.tracks[0].clips[0].offset = 3
        p.tracks[0].clips[0].start = 10
        #expect(p.flatNotes().map(\.start) == [10, 11, 14, 15])
        #expect(p.flatNotes().allSatisfy { $0.start + $0.length <= 17.0001 })
    }

    @Test func swingOnlyMovesTheOffbeats() {
        var p = song((0..<4).map { Note(start: Double($0) * 0.25, length: 0.1, key: 60) })
        p.swing = 1
        let s = p.flatNotes().map(\.start)
        #expect(s[0] == 0 && abs(s[1] - 1 / 3.0) < 1e-6 && s[2] == 0.5 && s[3] > 0.8)
    }

    @Test func movingStopsAtTheEdges() {
        var n = [Note(start: 0, length: 1, key: 126), Note(start: 1, length: 1, key: 100)]
        NoteTools.move(&n, Set(n.map(\.id)), beats: -3, keys: 5, length: 4)
        #expect(n.map(\.start) == [0, 1] && n.map(\.key) == [127, 101])
        NoteTools.move(&n, Set(n.map(\.id)), beats: 9, keys: -200, length: 4)
        #expect(n[1].start < 4 && n.map(\.key) == [26, 0])
    }

    @Test func choppingAndLegato() {
        var n = [Note(start: 0, length: 1, key: 60)]
        let made = NoteTools.chop(&n, Set(n.map(\.id)), grid: 0.25)
        #expect(n.count == 4 && made.count == 4)
        n.remove(at: 1)
        NoteTools.legato(&n, Set(n.map(\.id)), end: 4)
        #expect(n.map(\.length) == [0.5, 0.25, 3.25])
    }

    @Test func drumLoopsAreWellFormed() {
        for loop in DrumLoop.all {
            let p = loop.pattern()
            #expect(!p.notes.isEmpty && p.length == loop.length)
            #expect(p.notes.allSatisfy { $0.end <= p.length + 1e-6 }, "\(loop.name)")
            for bar in loop.bars { for row in bar { #expect([12, 16, 32].contains(row.steps.count), "\(loop.name) \(row.steps)") } }
        }
        #expect(Set(DrumLoop.all.map(\.name)).count == DrumLoop.all.count)
    }
}
