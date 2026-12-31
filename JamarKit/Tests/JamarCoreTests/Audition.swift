import Foundation
import Testing
@testable import JamarCore

// Writes a short phrase with every bundled sound, to listen to them:
//   JAMAR_AUDITION=/some/folder swift test --filter audition
@Test(.enabled(if: ProcessInfo.processInfo.environment["JAMAR_AUDITION"] != nil))
func audition() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JAMAR_AUDITION"]!)
    try await withThrowingTaskGroup(of: Void.self) { group in
        for sound in catalog.sounds {
            group.addTask {
                func notes(_ list: [(Double, Double, Int)], _ shift: Int) -> [Note] { list.map { Note(start: $0.0, length: $0.1, key: $0.2 + shift, velocity: 105) } }
                let riff: [(Double, Double, Int)] = [(0, 0.45, 57), (0.5, 0.2, 57), (0.75, 0.45, 60), (1.5, 0.45, 64), (2, 0.9, 62), (3, 0.45, 60), (3.5, 0.45, 55), (4, 2, 57)]
                let chord: [(Double, Double, Int)] = [57, 60, 64].map { (0, 3.5, $0) } + [53, 57, 60].map { (4, 3.5, $0) }
                var p: Project
                switch sound.category {
                case "Drums":
                    p = song([])
                    p.patterns[0] = DrumLoop.all.first { $0.name == (sound.name == "Hardstyle Kit" ? "Hardstyle" : "Boom Bap") }!.pattern()
                    if sound.name == "Hardstyle Kit" { p.tempo = 150 }
                    p.tracks[0].clips = [Clip(start: 0, length: 8, pattern: p.patterns[0].id)]
                case "Kicks":
                    p = song([55, 55, 55, 55, 51, 51, 58, 53].enumerated().map { Note(start: Double($0.offset), length: 0.25, key: $0.element, velocity: 120) }, length: 8)
                    p.tempo = 150
                case "Bass": p = song(notes(riff, -24), length: 8)
                case "Pads", "Brass & FX": p = song(notes(chord, 0), length: 8)
                default: p = song(notes(riff, 12), length: 8)
                }
                p.name = sound.name
                p.tracks[0].instrument = catalog.instrument(sound.name)
                var o = ExportOptions(); o.bitrate = 160; o.normalize = true
                let file = sound.name.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.replacingOccurrences(of: " ", with: "-")
                try Exporter.export(p, sounds: TestSounds.shared, to: folder.appendingPathComponent(file + ".mp3"), options: o)
            }
        }
        try await group.waitForAll()
    }
}

// Writes the demo song for the website, one file per track and its notes:
//   JAMAR_STEMS=/some/folder swift test --filter stems
@Test(.enabled(if: ProcessInfo.processInfo.environment["JAMAR_STEMS"] != nil))
func stems() throws {
    struct Out: Encodable { struct T: Encodable { var name: String, color: Int, drums: Bool, instrument: String, notes: [[Double]] }; var tempo: Double, end: Double, tracks: [T] }
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JAMAR_STEMS"]!)
    let song = Templates.demo(catalog: catalog)
    var out = Out(tempo: song.tempo, end: song.end, tracks: [])
    for (i, track) in song.tracks.enumerated() {
        var solo = song
        solo.tracks[i].solo = true
        var o = ExportOptions(); o.bitrate = 128
        try Exporter.export(solo, sounds: TestSounds.shared, to: folder.appendingPathComponent("track\(i + 1).mp3"), options: o)
        out.tracks.append(.init(name: track.name, color: track.color, drums: track.kind == .drums, instrument: track.instrument?.name ?? "",
                                notes: song.flatNotes().filter { $0.track == i }.map { [$0.start, ($0.length * 1000).rounded() / 1000, Double($0.key), Double($0.velocity)] }))
    }
    try JSONEncoder().encode(out).write(to: folder.appendingPathComponent("demo.json"))
}

// Writes every second key of every tuned sound as raw samples (32-bit float, 24 kHz, 0.8 s each), for tools/check_tuning.py:
//   JAMAR_TUNING=/some/folder swift test --filter tuning
@Test(.enabled(if: ProcessInfo.processInfo.environment["JAMAR_TUNING"] != nil))
func tuning() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JAMAR_TUNING"]!)
    try await withThrowingTaskGroup(of: Void.self) { group in
        for sound in catalog.sounds where sound.drums != true {
            group.addTask {
                var out = Data()
                for key in 24...96 {
                    let e = Engine(sampleRate: 24000)
                    e.update(song([Note(start: 0, length: 1.6, key: key)], instrument: catalog.instrument(sound.name)), sounds: TestSounds.shared)
                    e.play(from: 0)
                    render(e, 0.8).l.withUnsafeBytes { out.append(contentsOf: $0) }
                }
                try out.write(to: folder.appendingPathComponent(sound.name + ".f32"))
            }
        }
        try await group.waitForAll()
    }
}
