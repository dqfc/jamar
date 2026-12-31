// SoundFonts and recordings, as the engine wants them.
import CEngine
import Foundation

public final class SoundFont: @unchecked Sendable {
    public struct Preset: Hashable, Identifiable, Sendable {
        public let index: Int, bank: Int, number: Int, name: String
        public var id: Int { index }
        public var isDrums: Bool { bank >= 128 }
    }

    public let name: String                      // file name without extension
    public let url: URL
    public let presets: [Preset]
    let handle: OpaquePointer

    // Reads .sf2 and .sf3 files.
    public init?(url: URL) {
        guard let handle = je_font_open(url.path) else { return nil }
        self.handle = handle
        self.url = url
        name = url.deletingPathExtension().lastPathComponent
        presets = (0..<Int(je_font_preset_count(handle))).map { i in
            let name = String(cString: je_font_preset_name(handle, Int32(i))).trimmingCharacters(in: .whitespacesAndNewlines)
            let bank = Int(je_font_preset_bank(handle, Int32(i))), number = Int(je_font_preset_number(handle, Int32(i)))
            return Preset(index: i, bank: bank, number: number, name: name.isEmpty ? "Preset \(bank):\(number)" : name)
        }
    }
    deinit { je_font_close(handle) }

    // The best match: the same preset, or the same number in the main bank, or just the first.
    public func index(bank: Int, preset: Int) -> Int {
        for (b, p) in [(bank, preset), (bank >= 128 ? 128 : 0, bank >= 128 ? 0 : preset)] {
            let i = Int(je_font_find(handle, Int32(b), Int32(p)))
            if i >= 0 { return i }
        }
        return 0
    }

    // By name first: the numbers change when a sound is taken out of the bundled library.
    public func index(of ref: InstrumentRef) -> Int {
        presets.first { $0.name == ref.name && $0.isDrums == (ref.bank >= 128) }?.index ?? index(bank: ref.bank, preset: ref.preset)
    }

    public func keyRange(preset index: Int) -> ClosedRange<Int> {
        var low: Int32 = 0, high: Int32 = 127
        je_font_preset_range(handle, Int32(index), &low, &high)
        return low <= high ? Int(low)...Int(high) : 0...127
    }
}

public final class AudioSample: @unchecked Sendable {
    public let seconds: Double
    public let peaks: [Float]                    // for drawing, 100 a second
    let handle: OpaquePointer

    public init?(left: UnsafePointer<Float>, right: UnsafePointer<Float>?, frames: Int, rate: Double) {
        guard let handle = je_audio_create(left, right, Int64(frames), rate) else { return nil }
        self.handle = handle
        seconds = Double(frames) / rate
        let step = max(1, Int(rate / 100))
        peaks = stride(from: 0, to: frames, by: step).map { start in
            var top: Float = 0
            for i in start..<min(frames, start + step) { top = max(top, abs(left[i]), right.map { abs($0[i]) } ?? 0) }
            return top
        }
    }
    deinit { je_audio_release(handle) }
}
