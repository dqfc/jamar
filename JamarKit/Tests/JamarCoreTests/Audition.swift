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
                    p.patterns[0] = DrumLoop.all.first { $0.name == "Boom Bap" }!.pattern()
                    p.tracks[0].clips = [Clip(start: 0, length: 8, pattern: p.patterns[0].id)]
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
