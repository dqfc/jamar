// The songs on this device. Each is a folder with song.json and its recordings;
// .jamar files are made from that when a song is shared.
import Foundation
import JamarCore

struct SongInfo: Identifiable, Hashable {
    let id: String, name: String, date: Date, tracks: Int, tempo: Double
    let colors: [Int]
}

final class SongStore: @unchecked Sendable {
    let root = URL.applicationSupportDirectory.appending(path: "Songs", directoryHint: .isDirectory)
    private let queue = DispatchQueue(label: "songs")

    func folder(_ id: String) -> URL { root.appending(path: id, directoryHint: .isDirectory) }
    func audio(_ id: String) -> URL { folder(id).appending(path: "audio", directoryHint: .isDirectory) }
    private func file(_ id: String) -> URL { folder(id).appending(path: "song.json") }

    func create(_ project: Project) throws -> String {
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: audio(id), withIntermediateDirectories: true)
        try write(project, id)
        return id
    }

    private func write(_ project: Project, _ id: String) throws { try JSONEncoder().encode(project).write(to: file(id), options: .atomic) }

    func save(_ project: Project, _ id: String, failed: @escaping @Sendable (String) -> Void) {
        queue.async { [self] in
            guard FileManager.default.fileExists(atPath: folder(id).path) else { return }        // it was deleted
            do { try write(project, id) } catch { failed(error.localizedDescription) }
        }
    }
    // Waits until everything is on the disk.
    func flush() { queue.sync {} }

    func load(_ id: String) throws -> Project {
        flush()
        var project = try JSONDecoder().decode(Project.self, from: Data(contentsOf: file(id)))
        project.sanitize()
        return project
    }

    func list() -> [SongInfo] {
        flush()
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.compactMap { id -> SongInfo? in
            guard let p = try? JSONDecoder().decode(Project.self, from: Data(contentsOf: file(id))) else { return nil }
            let date = (try? file(id).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return SongInfo(id: id, name: p.name, date: date, tracks: p.tracks.count, tempo: p.tempo, colors: p.tracks.map(\.color))
        }.sorted { $0.date > $1.date }
    }

    func delete(_ id: String) { flush(); try? FileManager.default.removeItem(at: folder(id)) }

    func duplicate(_ id: String) throws -> String {
        var project = try load(id)
        project.name += " Copy"
        let copy = try create(project)
        try? FileManager.default.removeItem(at: audio(copy))
        try FileManager.default.copyItem(at: audio(id), to: audio(copy))
        return copy
    }

    // --- .jamar files ---
    func pack(_ project: Project, _ id: String, fonts: [URL], to url: URL) throws {
        var project = project, audio: [String: Data] = [:], extra: [String: Data] = [:]
        project.tidy()
        for name in Set(project.tracks.flatMap(\.clips).compactMap(\.audio?.file)) {
            audio[name] = try Data(contentsOf: self.audio(id).appending(path: name), options: .mappedIfSafe)
        }
        for font in fonts { extra[font.lastPathComponent] = try Data(contentsOf: font, options: .mappedIfSafe) }
        try JamarFile(project: project, audio: audio, fonts: extra).write(to: url)
    }

    func unpack(_ url: URL, into library: SoundLibrary) throws -> String {
        let file = try JamarFile(contentsOf: url)
        var project = file.project
        for (name, data) in file.fonts {
            let path = name as NSString, old = path.deletingPathExtension
            let new = try library.add(data, name: old, type: path.pathExtension)
            if new != old { for i in project.tracks.indices where project.tracks[i].instrument?.font == old { project.tracks[i].instrument?.font = new } }
        }
        let id = try create(project)
        for (name, data) in file.audio { try data.write(to: audio(id).appending(path: name)) }
        return id
    }
}
