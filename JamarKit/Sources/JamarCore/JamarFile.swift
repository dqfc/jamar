// Reading and writing .jamar files.
//
// A .jamar file is an ordinary ZIP archive (without compression):
//   project.json        the song
//   audio/...           recordings that the song uses
//   soundfonts/...      SoundFonts that did not come with the app, if included
import Foundation

public enum JamarError: LocalizedError, Equatable {
    case notJamar, damaged, tooNew, cannotWrite(String), encoder

    public var errorDescription: String? {
        switch self {
        case .notJamar: "This is not a Jamar project."
        case .damaged: "This project is damaged and cannot be opened."
        case .tooNew: "This project was made with a newer version of Jamar. Update the app to open it."
        case .cannotWrite(let why): "The file could not be saved. \(why)"
        case .encoder: "The MP3 encoder could not start."
        }
    }
}

public struct JamarFile {
    public var project: Project
    public var audio: [String: Data]
    public var fonts: [String: Data]

    public init(project: Project, audio: [String: Data] = [:], fonts: [String: Data] = [:]) {
        self.project = project; self.audio = audio; self.fonts = fonts
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var project = project
        project.version = Project.formatVersion
        var entries = [("project.json", try encoder.encode(project))]
        entries += audio.sorted { $0.key < $1.key }.map { ("audio/" + $0.key, $0.value) }
        entries += fonts.sorted { $0.key < $1.key }.map { ("soundfonts/" + $0.key, $0.value) }
        do { try ZipStore.write(entries, to: url) } catch { throw JamarError.cannotWrite(error.localizedDescription) }
    }

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let entries = try ZipStore.read(data)
        guard let json = entries["project.json"] else { throw JamarError.notJamar }
        struct Head: Decodable { var version: Int }
        let decoder = JSONDecoder()
        guard let head = try? decoder.decode(Head.self, from: json) else { throw JamarError.damaged }
        guard head.version <= Project.formatVersion else { throw JamarError.tooNew }
        do { project = try decoder.decode(Project.self, from: json) } catch { throw JamarError.damaged }
        project.sanitize()
        audio = [:]; fonts = [:]
        for (name, data) in entries {
            // Only the last part of a name is used, so a file cannot point outside its folder.
            let last = (name as NSString).lastPathComponent
            guard !last.isEmpty, last != ".", last != ".." else { continue }
            if name.hasPrefix("audio/") { audio[last] = data }
            if name.hasPrefix("soundfonts/") { fonts[last] = data }
        }
    }
}

// As much of the ZIP format as is needed for files that are stored, not compressed.
enum ZipStore {
    static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    static func crc(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { raw in ~raw.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
    }

    static func write(_ entries: [(String, Data)], to url: URL) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString)
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let file = try FileHandle(forWritingTo: temporary)
            var directory = Data(), position: UInt32 = 0
            for (name, data) in entries {
                guard data.count < 0x7FFF_FFFF, UInt64(position) + UInt64(data.count) < 0xF000_0000 else { throw CocoaError(.fileWriteOutOfSpace) }
                let bytes = Data(name.utf8)
                var common = Data()
                common.put(UInt16(20)); common.put(UInt16(0x0800)); common.put(UInt16(0))      // version, UTF-8 names, stored
                common.put(UInt16(0)); common.put(UInt16(0x21))                                // 1 January 1980
                common.put(crc(data)); common.put(UInt32(data.count)); common.put(UInt32(data.count))
                common.put(UInt16(bytes.count)); common.put(UInt16(0))
                var head = Data(); head.put(UInt32(0x0403_4B50)); head.append(common); head.append(bytes)
                directory.put(UInt32(0x0201_4B50)); directory.put(UInt16(20)); directory.append(common)
                directory.put(UInt16(0)); directory.put(UInt16(0)); directory.put(UInt16(0)); directory.put(UInt32(0)); directory.put(position)
                directory.append(bytes)
                try file.write(contentsOf: head)
                try file.write(contentsOf: data)
                position += UInt32(head.count + data.count)
            }
            var end = Data(); end.put(UInt32(0x0605_4B50)); end.put(UInt32(0))
            end.put(UInt16(entries.count)); end.put(UInt16(entries.count)); end.put(UInt32(directory.count)); end.put(position); end.put(UInt16(0))
            try file.write(contentsOf: directory + end)
            try file.close()
            // Replaces an existing file in one go, and only now that everything has gone well.
            guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    static func read(_ data: Data) throws -> [String: Data] {
        let base = data.startIndex
        func u16(_ at: Int) throws -> Int {
            guard at >= 0, at + 2 <= data.count else { throw JamarError.damaged }
            return Int(data[base + at]) | Int(data[base + at + 1]) << 8
        }
        func u32(_ at: Int) throws -> Int { try u16(at) | u16(at + 2) << 16 }
        guard data.count >= 22, try u32(0) == 0x0403_4B50 else { throw JamarError.notJamar }
        var end = data.count - 22
        while try u32(end) != 0x0605_4B50 {
            end -= 1
            guard end >= 0, end > data.count - 66_000 else { throw JamarError.damaged }
        }
        var out: [String: Data] = [:], at = try u32(end + 16)
        for _ in 0..<(try u16(end + 10)) {
            guard try u32(at) == 0x0201_4B50, try u16(at + 10) == 0 else { throw JamarError.damaged }
            let size = try u32(at + 24), nameSize = try u16(at + 28), local = try u32(at + 42), crc32 = try u32(at + 16)
            guard at + 46 + nameSize <= data.count else { throw JamarError.damaged }
            let name = String(decoding: data[(base + at + 46)..<(base + at + 46 + nameSize)], as: UTF8.self)
            let start = try local + 30 + u16(local + 26) + u16(local + 28)
            guard try u32(local) == 0x0403_4B50, start + size <= data.count else { throw JamarError.damaged }
            let content = data.subdata(in: (base + start)..<(base + start + size))
            guard crc(content) == UInt32(crc32) else { throw JamarError.damaged }
            out[name] = content
            at += 46 + nameSize + (try u16(at + 30)) + (try u16(at + 32))
        }
        return out
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T) { Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) } }
}
