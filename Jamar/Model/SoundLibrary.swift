// Finds SoundFonts and recordings, and keeps the ones in use open.
import AVFoundation
import Foundation
import JamarCore

final class SoundLibrary: SoundSource, @unchecked Sendable {
    static let folder = URL.documentsDirectory.appending(path: "SoundFonts", directoryHint: .isDirectory)
    let catalog: Catalog
    private let lock = NSLock()                  // exports run in the background
    private var fonts: [String: SoundFont] = [:]
    private var recordings: [String: AudioSample] = [:]
    private var audioFolder = URL.temporaryDirectory

    init() {
        catalog = Bundle.main.url(forResource: "jamar-sounds", withExtension: "json").flatMap { try? Catalog(contentsOf: $0) } ?? Catalog()
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
    }

    private func url(of font: String) -> URL? {
        if let url = Bundle.main.url(forResource: font, withExtension: "sf2") { return url }
        return ["sf2", "sf3", "SF2", "SF3"].map { Self.folder.appending(path: font + "." + $0) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func font(named name: String) -> SoundFont? {
        lock.withLock {
            if let font = fonts[name] { return font }
            let font = url(of: name).flatMap(SoundFont.init(url:))
            fonts[name] = font
            return font
        }
    }

    static func isBundled(_ font: String) -> Bool { font == InstrumentRef.generalUser || font == InstrumentRef.jamar }
    func file(of font: String) -> URL? { Self.isBundled(font) ? nil : url(of: font) }

    // The SoundFonts that were added, also those put there with the Files app.
    func added() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["sf2", "sf3"].contains($0.pathExtension.lowercased()) }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    // Copies a SoundFont into the app. Returns the name it has from now on.
    func add(_ data: Data, name: String, type: String) throws -> String {
        var free = name, number = 2
        while Self.isBundled(free) || url(of: free) != nil {
            if let old = url(of: free), let size = try? old.resourceValues(forKeys: [.fileSizeKey]).fileSize, size == data.count { return free }
            free = "\(name) \(number)"; number += 1
        }
        let target = Self.folder.appending(path: free + "." + type.lowercased())
        try data.write(to: target, options: .atomic)
        guard let font = SoundFont(url: target), !font.presets.isEmpty else {
            try? FileManager.default.removeItem(at: target)
            throw StudioError("“\(name)” is not a SoundFont that Jamar can read.")
        }
        lock.withLock { fonts[free] = font }
        return free
    }

    func remove(_ font: String) {
        guard let url = file(of: font) else { return }
        lock.withLock { fonts[font] = nil }
        try? FileManager.default.removeItem(at: url)
    }

    // --- recordings ---
    func use(audioIn folder: URL) { lock.withLock { audioFolder = folder; recordings = [:] } }
    func loaded(_ file: String) -> AudioSample? { lock.withLock { recordings[file] } }

    func audio(named file: String) -> AudioSample? {
        let (known, url) = lock.withLock { (recordings[file], audioFolder.appending(path: file)) }
        if let known { return known }
        guard let sample = try? Self.read(url) else { return nil }
        lock.withLock { recordings[file] = sample }
        return sample
    }

    static let longest = 15.0 * 60               // everything is held in memory

    static func read(_ url: URL) throws -> AudioSample {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = min(file.length, AVAudioFramePosition(longest * format.sampleRate))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { throw StudioError("This recording is empty.") }
        try file.read(into: buffer, frameCount: AVAudioFrameCount(frames))
        guard let channels = buffer.floatChannelData,
              let sample = AudioSample(left: channels[0], right: format.channelCount > 1 ? channels[1] : nil, frames: Int(buffer.frameLength), rate: format.sampleRate)
        else { throw StudioError("This recording cannot be read.") }
        return sample
    }
}

// What the live engine sees: recordings that are still being read are left out until they are ready.
final class LiveSounds: SoundSource {
    let library: SoundLibrary
    init(_ library: SoundLibrary) { self.library = library }
    func font(named name: String) -> SoundFont? { library.font(named: name) }
    func audio(named file: String) -> AudioSample? { library.loaded(file) }
}

struct StudioError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
