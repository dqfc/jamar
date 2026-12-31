// Reads standard MIDI files (.mid), one track for each instrument in them.
import Foundation

public enum MIDIFile {
    public static func project(from data: Data, name: String) throws -> Project {
        var r = Reader(bytes: [UInt8](data))
        guard try r.text(4) == "MThd", try r.u32() >= 6 else { throw JamarError.damaged }
        let format = try r.u16(), trackCount = try r.u16(), division = try r.u16()
        _ = format
        guard division & 0x8000 == 0, division > 0 else { throw JamarError.damaged }
        let ticks = Double(division)

        struct Part: Hashable { var track: Int, channel: Int }
        var notes: [Part: [Note]] = [:], programs: [Part: (bank: Int, program: Int)] = [:], names: [Int: String] = [:], order: [Part] = []
        var project = Project(name: name)
        project.tempo = 120
        var gotTempo = false

        for t in 0..<trackCount {
            guard r.at + 8 <= r.bytes.count else { break }
            let id = try r.text(4), size = try r.u32(), end = min(r.bytes.count, r.at + size)
            defer { r.at = end }
            guard id == "MTrk" else { continue }
            var time = 0, status = 0, open: [Int: [(start: Int, velocity: Int)]] = [:], banks = [Int](repeating: 0, count: 16)
            while r.at < end {
                time += try r.variable()
                var byte = try r.u8()
                if byte < 0x80 { r.at -= 1; byte = status } else if byte < 0xF0 { status = byte }
                let channel = byte & 15, part = Part(track: t, channel: channel)
                func close(_ key: Int) {
                    guard var list = open[channel << 8 | key], !list.isEmpty else { return }
                    let begun = list.removeFirst()
                    open[channel << 8 | key] = list
                    if notes[part] == nil { order.append(part) }
                    notes[part, default: []].append(Note(start: Double(begun.start) / ticks, length: max(0.03, Double(time - begun.start) / ticks),
                                                         key: key, velocity: max(1, begun.velocity)))
                }
                switch byte >> 4 {
                case 8:
                    let key = try r.u8() & 127; _ = try r.u8(); close(key)
                case 9:
                    let key = try r.u8() & 127, velocity = try r.u8() & 127
                    if velocity == 0 { close(key) } else { open[channel << 8 | key, default: []].append((time, velocity)) }
                case 10, 14: _ = try r.u16()
                case 11:
                    let controller = try r.u8(), value = try r.u8()
                    if controller == 0 { banks[channel] = value }
                case 12:
                    let program = try r.u8() & 127
                    if programs[part] == nil { programs[part] = (banks[channel], program) }
                case 13: _ = try r.u8()
                default:
                    if byte == 0xFF {
                        let type = try r.u8(), count = try r.variable(), stop = min(r.bytes.count, r.at + count)
                        if type == 0x51, count == 3, !gotTempo {
                            project.tempo = 60_000_000 / Double(max(1, try r.u8() << 16 | r.u8() << 8 | r.u8()))
                            gotTempo = true
                        } else if type == 0x58, count >= 2, time == 0 {
                            let top = try r.u8(), bottom = 1 << (try r.u8() & 7)
                            project.beatsPerBar = max(1, top * 4 / bottom)
                        } else if type == 3, names[t] == nil {
                            names[t] = String(decoding: r.bytes[r.at..<stop], as: UTF8.self).trimmingCharacters(in: .controlCharacters.union(.whitespaces))
                        }
                        r.at = stop
                    } else if byte == 0xF0 || byte == 0xF7 {
                        let count = try r.variable()
                        r.at = min(r.bytes.count, r.at + count)
                    } else { throw JamarError.damaged }
                }
            }
        }

        let seconds: [Int: Int] = Dictionary(grouping: order, by: \.track).mapValues(\.count)
        for (i, part) in order.prefix(Project.maxTracks).enumerated() {
            let drums = part.channel == 9, program = programs[part] ?? (0, 0)
            var title = names[part.track] ?? ""
            if title.isEmpty || seconds[part.track, default: 1] > 1 { title = drums ? "Drums" : "Channel \(part.channel + 1)" }
            var track = Track(name: title, kind: drums ? .drums : .instrument, color: i,
                              instrument: InstrumentRef(font: InstrumentRef.generalUser, bank: drums ? 128 : program.bank, preset: program.program, name: title))
            let list = notes[part]!.sorted { $0.start < $1.start }
            let length = max(project.bars(list.map(\.end).max() ?? 4), Double(project.beatsPerBar))
            let pattern = Pattern(name: title, length: length, notes: list)
            project.patterns.append(pattern)
            track.clips = [Clip(start: 0, length: length, pattern: pattern.id)]
            project.tracks.append(track)
        }
        project.sanitize()
        project.loopEnd = min(16, max(4, project.end))
        return project
    }

    struct Reader {
        let bytes: [UInt8]
        var at = 0
        mutating func u8() throws -> Int { guard at < bytes.count else { throw JamarError.damaged }; at += 1; return Int(bytes[at - 1]) }
        mutating func u16() throws -> Int { try u8() << 8 | u8() }
        mutating func u32() throws -> Int { try u16() << 16 | u16() }
        mutating func text(_ n: Int) throws -> String { try String(decoding: (0..<n).map { _ in UInt8(try u8()) }, as: UTF8.self) }
        mutating func variable() throws -> Int {
            var v = 0
            for _ in 0..<4 { let b = try u8(); v = v << 7 | b & 127; if b < 128 { return v } }
            return v
        }
    }
}
