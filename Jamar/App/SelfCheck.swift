// Only in simulator builds: shows a page for a screenshot, or tries the parts
// that need Apple's frameworks. See .github/workflows/build.yml.
#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import JamarCore

enum SelfCheck {
    static var active: Bool { UserDefaults.standard.string(forKey: "page") != nil }
    static var sheet: Sheet? {
        switch UserDefaults.standard.string(forKey: "sheet") {
        case "songs": .songs
        case "export": .export
        case "loops": .loops
        case "settings": .settings
        default: nil
        }
    }

    @MainActor static func run(_ studio: Studio) {
        let d = UserDefaults.standard
        guard let page = d.string(forKey: "page") else { return }
        studio.page = Page(rawValue: page) ?? .song
        studio.showsKeys = d.bool(forKey: "keys")
        if studio.project.tracks.indices.contains(d.integer(forKey: "track")) { studio.select(track: studio.project.tracks[d.integer(forKey: "track")].id) }
        if d.bool(forKey: "landscape"), let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print($0) }
        }
        guard d.bool(forKey: "check") else { return }
        studio.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            var report = "position after 4 s: \(studio.levels.position) beats, level \(studio.levels.left), voices \(studio.engine.voices), failure: \(studio.host.failure ?? "none")\n"
            studio.stop()
            let url = URL.temporaryDirectory.appending(path: "check.mp3")
            do {
                let started = Date()
                try Exporter.export(studio.project, sounds: studio.sounds, to: url)
                report += "mp3: \(try Data(contentsOf: url).count) bytes in \(Date().timeIntervalSince(started)) s\n"
                try studio.store.pack(studio.project, studio.songID, fonts: [], to: URL.temporaryDirectory.appending(path: "check.jamar"))
                studio.importFile(URL.temporaryDirectory.appending(path: "check.jamar"))
                report += "jamar: \(studio.message ?? "opened \(studio.project.name)")\n"
                studio.message = nil
                studio.importFile(url)
                report += "audio import: \(studio.message ?? "\(studio.track?.name ?? "-"), \(studio.clip?.audio?.seconds ?? 0) s")\n"
                studio.undo()
            } catch { report += "error: \(error)\n" }
            report += "fonts: \(Plugins.all(studio.sounds, added: []).map { "\($0.name) \($0.count)" })\n"
            try? report.write(to: URL.documentsDirectory.appending(path: "check.txt"), atomically: true, encoding: .utf8)
        }
    }
}
#endif
