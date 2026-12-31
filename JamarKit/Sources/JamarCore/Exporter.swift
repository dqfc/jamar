// Turns the finished song into an MP3 or WAV file, much faster than it plays.
import CLame
import Foundation

public struct ExportOptions: Equatable, Sendable {
    public enum Format: String, CaseIterable, Sendable { case mp3 = "MP3", wav = "WAV" }
    public var format = Format.mp3
    public var bitrate = 320                     // kbit/s, for MP3
    public var bits = 24                         // 16 or 24, for WAV
    public var normalize = false
    public var artist = ""
    // Only this part, in beats; otherwise the whole song with everything that rings on.
    public var range: ClosedRange<Double>?
    public init() {}
}

public enum Exporter {
    public static let sampleRate = 44100.0

    // Calculates the song. progress gets 0...1 and returns false to cancel; then the result is nil.
    static func render(_ project: Project, sounds: SoundSource, options: ExportOptions, progress: (Double) -> Bool,
                       use: (UnsafePointer<Float>, UnsafePointer<Float>, Int) throws -> Void) rethrows -> Bool {
        let engine = Engine(sampleRate: sampleRate)
        var project = project
        project.loopOn = false
        if options.normalize { project.masterVolume = min(project.masterVolume, 0.8) }
        engine.update(project, sounds: sounds, playToEnd: options.range == nil)
        let from = options.range?.lowerBound ?? 0, to = options.range?.upperBound ?? project.bars(project.end)
        let songFrames = Int((max(0, to - from) * 60 / project.tempo * sampleRate).rounded())
        let tail = options.range == nil ? Int(12 * sampleRate) : 0
        let block = 1024
        let l = UnsafeMutablePointer<Float>.allocate(capacity: block), r = UnsafeMutablePointer<Float>.allocate(capacity: block)
        defer { l.deallocate(); r.deallocate() }
        engine.play(from: from)
        var skip = 64                            // the limiter looks this far ahead
        var done = 0, quiet = 0
        while done < songFrames + tail {
            let wanted = min(block, (done < songFrames ? songFrames : songFrames + tail) - done + skip)
            engine.render(l, r, wanted)
            let n = max(0, wanted - skip), offset = wanted - n
            skip -= offset
            if n > 0 { try use(l + offset, r + offset, n) }
            done += n
            if done > songFrames {
                // The song is over. Stop once the last echo is gone.
                let peak = (0..<wanted).reduce(Float(0)) { max($0, abs(l[$1]), abs(r[$1])) }
                quiet = peak < 0.0005 ? quiet + n : 0
                if quiet > Int(sampleRate * 0.4) { break }
            }
            guard progress(min(1, Double(done) / Double(max(1, songFrames)))) else { return false }
        }
        return true
    }

    // Returns false if it was cancelled; then no file is left behind.
    @discardableResult
    public static func export(_ project: Project, sounds: SoundSource, to url: URL, options: ExportOptions = ExportOptions(),
                              progress: @escaping (Double) -> Bool = { _ in true }) throws -> Bool {
        var gain: Float = 1
        let passes = options.normalize ? 2.0 : 1.0
        if options.normalize {
            var peak: Float = 0
            let finished = render(project, sounds: sounds, options: options, progress: { progress($0 / passes) }) { l, r, n in
                for i in 0..<n { peak = max(peak, abs(l[i]), abs(r[i])) }
            }
            guard finished else { return false }
            if peak > 0.001 { gain = 0.97 / peak }
        }
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw JamarError.cannotWrite("") }
        let file = try FileHandle(forWritingTo: url)
        let writer: SoundWriter = options.format == .mp3 ? try MP3Writer(file, project: project, options: options) : try WAVWriter(file, bits: options.bits)
        var left = [Float](), right = [Float]()
        do {
            let finished = try render(project, sounds: sounds, options: options, progress: { progress((passes - 1 + $0) / passes) }) { l, r, n in
                left.removeAll(keepingCapacity: true); right.removeAll(keepingCapacity: true)
                for i in 0..<n { left.append(l[i] * gain); right.append(r[i] * gain) }
                try writer.write(left, right)
            }
            if finished { try writer.finish() }
            try file.close()
            if !finished { try? FileManager.default.removeItem(at: url) }
            return finished
        } catch {
            try? file.close()
            try? FileManager.default.removeItem(at: url)
            throw error is JamarError ? error : JamarError.cannotWrite(error.localizedDescription)
        }
    }
}

protocol SoundWriter {
    func write(_ left: [Float], _ right: [Float]) throws
    func finish() throws
}

final class WAVWriter: SoundWriter {
    let file: FileHandle, bits: Int
    var bytes = 0

    init(_ file: FileHandle, bits: Int) throws { self.file = file; self.bits = bits; try file.write(contentsOf: header()) }

    func header() -> Data {
        var d = Data("RIFF".utf8)
        let rate = UInt32(Exporter.sampleRate), frame = 2 * bits / 8
        d.put(UInt32(36 + bytes)); d.append(Data("WAVEfmt ".utf8)); d.put(UInt32(16)); d.put(UInt16(1)); d.put(UInt16(2)); d.put(rate)
        d.put(rate * UInt32(frame)); d.put(UInt16(frame)); d.put(UInt16(bits)); d.append(Data("data".utf8)); d.put(UInt32(bytes))
        return d
    }
    func write(_ left: [Float], _ right: [Float]) throws {
        var out = [UInt8](); out.reserveCapacity(left.count * 2 * bits / 8)
        let scale = Float(1 << (bits - 1)) - 1
        for i in left.indices {
            for v in [left[i], right[i]] {
                let s = Int32((max(-1, min(1, v)) * scale).rounded())
                for b in 0..<(bits / 8) { out.append(UInt8(truncatingIfNeeded: s >> Int32(8 * b))) }
            }
        }
        bytes += out.count
        try file.write(contentsOf: Data(out))
    }
    func finish() throws { try file.seek(toOffset: 0); try file.write(contentsOf: header()) }
}

final class MP3Writer: SoundWriter {
    let file: FileHandle, lame: OpaquePointer
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    var tagSize = 0

    init(_ file: FileHandle, project: Project, options: ExportOptions) throws {
        guard let lame = lame_init() else { throw JamarError.encoder }
        self.file = file; self.lame = lame
        lame_set_in_samplerate(lame, Int32(Exporter.sampleRate))
        lame_set_num_channels(lame, 2)
        lame_set_VBR(lame, vbr_off)
        lame_set_brate(lame, Int32(options.bitrate))
        lame_set_quality(lame, 3)
        id3tag_init(lame)
        id3tag_add_v2(lame)
        // LAME 3.100 takes text as Latin-1 or UTF-16 with a byte order mark.
        func tag(_ id: String, _ text: String) {
            guard !text.isEmpty else { return }
            let wide = [0xFEFF] + Array(text.utf16) + [0]
            _ = id3tag_set_textinfo_utf16(lame, id, wide)
        }
        tag("TIT2", project.name); tag("TPE1", options.artist)
        _ = id3tag_set_textinfo_latin1(lame, "TBPM", String(Int(project.tempo.rounded())))
        _ = id3tag_set_textinfo_latin1(lame, "TSSE", "Jamar")
        guard lame_init_params(lame) >= 0 else { lame_close(lame); throw JamarError.encoder }
    }
    deinit { lame_close(lame) }

    private func put(_ count: Int32) throws {
        guard count >= 0 else { throw JamarError.encoder }
        if count > 0 { try file.write(contentsOf: Data(buffer[0..<Int(count)])) }
    }
    func write(_ left: [Float], _ right: [Float]) throws {
        try put(lame_encode_buffer_ieee_float(lame, left, right, Int32(left.count), &buffer, Int32(buffer.count)))
    }
    func finish() throws {
        try put(lame_encode_flush(lame, &buffer, Int32(buffer.count)))
        // The first frame of music is replaced by one that tells players the exact length.
        let size = lame_get_lametag_frame(lame, &buffer, buffer.count)
        if size > 0, size <= buffer.count {
            let start = lame_get_id3v2_tag(lame, nil, 0)
            try file.seek(toOffset: UInt64(start))
            try file.write(contentsOf: Data(buffer[0..<size]))
        }
    }
}
