// Everything that can be done to tracks, clips and notes.
import Foundation
import JamarCore

extension Project {
    func newPatternName(_ base: String) -> String {
        let names = Set(patterns.map(\.name))
        return (1...).lazy.map { "\(base) \($0)" }.first { !names.contains($0) }!
    }
    mutating func change(_ clip: UUID, _ body: (inout Clip) -> Void) {
        for t in tracks.indices { if let c = tracks[t].clips.firstIndex(where: { $0.id == clip }) { body(&tracks[t].clips[c]); return } }
    }
}

extension Studio {
    // --- tracks ---
    func addTrack(_ kind: Track.Kind, instrument: InstrumentRef? = nil, name: String? = nil) {
        guard project.tracks.count < Project.maxTracks else { message = "A song can have \(Project.maxTracks) tracks."; return }
        let used = project.tracks.map { $0.color % Theme.tracks.count }
        let color = Theme.tracks.indices.min { a, b in used.filter { $0 == a }.count < used.filter { $0 == b }.count } ?? 0
        let ref = instrument ?? (kind == .drums ? .kit : kind == .instrument ? .piano : nil)
        let track = Track(name: name ?? ref?.name ?? "Audio", kind: kind, color: color, instrument: ref)
        edit { $0.tracks.append(track) }
        select(track: track.id)
    }
    func deleteTrack(_ id: UUID) {
        edit { $0.tracks.removeAll { $0.id == id } }
        if trackID == id { select(track: project.tracks.first?.id) }
    }
    func duplicateTrack(_ id: UUID) {
        guard project.tracks.count < Project.maxTracks, let i = project.tracks.firstIndex(where: { $0.id == id }) else { return }
        var copy = project.tracks[i]
        copy.id = UUID()
        for c in copy.clips.indices { copy.clips[c].id = UUID() }
        edit { $0.tracks.insert(copy, at: i + 1) }
        select(track: copy.id)
    }
    func moveTrack(_ id: UUID, by step: Int) {
        guard let i = project.tracks.firstIndex(where: { $0.id == id }), project.tracks.indices.contains(i + step) else { return }
        edit { $0.tracks.swapAt(i, i + step) }
    }
    func edit(track id: UUID, _ body: (inout Track) -> Void) { edit { p in if let i = p.tracks.firstIndex(where: { $0.id == id }) { body(&p.tracks[i]) } } }
    func live(track id: UUID, _ body: (inout Track) -> Void) { live { p in if let i = p.tracks.firstIndex(where: { $0.id == id }) { body(&p.tracks[i]) } } }

    func setInstrument(_ ref: InstrumentRef, for id: UUID) {
        edit(track: id) { t in
            if t.name == t.instrument?.name || t.clips.isEmpty { t.name = ref.name }      // a name the user typed stays
            t.instrument = ref
            t.kind = ref.bank >= 120 ? .drums : .instrument
        }
    }

    // --- clips ---
    func addClip(on id: UUID, at beat: Double, length: Double? = nil) {
        guard let t = project.tracks.firstIndex(where: { $0.id == id }), project.tracks[t].kind != .audio else { return }
        let start = NoteTools.snapDown(max(0, beat), Double(project.beatsPerBar))
        let next = project.tracks[t].clips.map(\.start).filter { $0 > beat }.min() ?? .infinity
        let before = project.tracks[t].clips.map(\.end).filter { $0 <= beat }.max() ?? 0
        let from = max(start, before)
        let fresh = Pattern(name: project.newPatternName(project.tracks[t].name), length: min(length ?? Double(project.beatsPerBar), next - from))
        let clip = Clip(start: from, length: fresh.length, pattern: fresh.id)
        edit { $0.patterns.append(fresh); $0.tracks[t].clips.append(clip) }
        select(clip: clip.id, on: id)
    }
    func deleteClip() {
        guard let clip, let t = trackIndex else { return }
        edit { $0.tracks[t].clips.removeAll { $0.id == clip.id } }
        select(clip: nil, on: project.tracks[t].id)
    }
    // Puts a copy right behind the clip. Both play the same pattern.
    func duplicateClip() {
        guard var copy = clip, let t = trackIndex else { return }
        copy.id = UUID()
        copy.start = copy.end
        while let other = project.tracks[t].clips.first(where: { $0.start < copy.end - 1e-6 && $0.end > copy.start + 1e-6 }) { copy.start = other.end }
        edit { $0.tracks[t].clips.append(copy) }
        select(clip: copy.id, on: project.tracks[t].id)
    }
    func makeUnique() {
        guard let clip, var copy = pattern else { return }
        copy.id = UUID()
        copy.name = project.newPatternName(track?.name ?? "Pattern")
        edit { p in p.patterns.append(copy); p.change(clip.id) { $0.pattern = copy.id } }
    }
    func splitClip(at beat: Double) {
        guard let clip, let t = trackIndex, beat > clip.start + 0.05, beat < clip.end - 0.05 else { message = "Move the playhead into the clip, then split it."; return }
        var right = clip
        right.id = UUID()
        right.start = beat; right.length = clip.end - beat; right.offset = clip.offset + beat - clip.start
        edit { p in p.change(clip.id) { $0.length = beat - clip.start }; p.tracks[t].clips.append(right) }
    }
    func renamePattern(_ name: String) {
        guard let id = clip?.pattern, !name.isEmpty else { return }
        edit { p in if let i = p.patterns.firstIndex(where: { $0.id == id }) { p.patterns[i].name = name } }
    }
    // Clips that were as long as their pattern stay that long.
    func setPatternLength(_ length: Double) {
        guard let pattern else { return }
        let length = min(256, max(1, length))
        edit { p in
            guard let i = p.patterns.firstIndex(where: { $0.id == pattern.id }) else { return }
            for t in p.tracks.indices {
                for c in p.tracks[t].clips.indices where p.tracks[t].clips[c].pattern == pattern.id && abs(p.tracks[t].clips[c].length - pattern.length) < 1e-6 {
                    let next = p.tracks[t].clips.map(\.start).filter { $0 > p.tracks[t].clips[c].start + 1e-6 }.min() ?? .infinity
                    p.tracks[t].clips[c].length = min(length, next - p.tracks[t].clips[c].start)
                }
            }
            p.patterns[i].length = length
        }
    }

    func add(_ loop: DrumLoop) {
        if track?.kind != .drums {
            if let drums = project.tracks.first(where: { $0.kind == .drums }) { select(track: drums.id) } else { addTrack(.drums) }
        }
        guard let t = trackIndex, project.tracks[t].kind == .drums else { return }
        let pattern = loop.pattern()
        let bar = Double(project.beatsPerBar)
        var start = NoteTools.snapDown(patternMode ? 0 : max(0, levels.position), bar)
        while let other = project.tracks[t].clips.first(where: { $0.start < start + pattern.length - 1e-6 && $0.end > start + 1e-6 }) { start = project.bars(other.end) }
        let clip = Clip(start: start, length: pattern.length, pattern: pattern.id)
        edit { $0.patterns.append(pattern); $0.tracks[t].clips.append(clip) }
        select(clip: clip.id, on: project.tracks[t].id)
    }

    // --- notes of the open pattern ---
    func liveNotes(_ body: (inout [Note]) -> Void) {
        guard let id = clip?.pattern else { return }
        live { p in if let i = p.patterns.firstIndex(where: { $0.id == id }) { body(&p.patterns[i].notes) } }
    }
    func editNotes(_ body: (inout [Note]) -> Void) { begin(); liveNotes(body); end() }

    // The chosen notes, or all if none are.
    var targets: Set<UUID> { chosen.isEmpty ? Set(pattern?.notes.map(\.id) ?? []) : chosen }

    func deleteNotes() { let ids = chosen; editNotes { $0.removeAll { ids.contains($0.id) } }; chosen = [] }
    func copyNotes() { let ids = targets; clipboard = (pattern?.notes ?? []).filter { ids.contains($0.id) } }
    func paste(at beat: Double? = nil) {
        guard let pattern, let first = clipboard.map(\.start).min() else { return }
        let from = NoteTools.snapDown(beat ?? patternBeat ?? 0, 1)
        let fresh = clipboard.map { Note(start: $0.start - first + from, length: $0.length, key: $0.key, velocity: $0.velocity) }.filter { $0.start < pattern.length }
        editNotes { $0 += fresh }
        chosen = Set(fresh.map(\.id))
    }
    // Copies the notes behind themselves; makes the pattern longer when they do not fit.
    func duplicateNotes() {
        guard let pattern else { return }
        let ids = targets, notes = pattern.notes.filter { ids.contains($0.id) }
        guard let first = notes.map(\.start).min(), let last = notes.map(\.end).max() else { return }
        let bar = Double(project.beatsPerBar)
        let unit = [1, 2, bar, bar * 2, bar * 4, bar * 8, bar * 16].first { $0 >= last - NoteTools.snapDown(first, 1) - 0.01 } ?? pattern.length
        let shift = chosen.isEmpty ? pattern.length : unit
        let fresh = notes.map { Note(start: $0.start + shift, length: $0.length, key: $0.key, velocity: $0.velocity) }
        begin()
        let needed = fresh.map(\.start).max()! + 0.01
        if needed > pattern.length { setLengthLive(pattern.id, max(shift * (chosen.isEmpty ? 2 : 1), project.bars(needed))) }
        liveNotes { $0 += fresh }
        end()
        chosen = Set(fresh.map(\.id))
    }
    private func setLengthLive(_ id: UUID, _ length: Double) {
        live { p in if let i = p.patterns.firstIndex(where: { $0.id == id }) { p.patterns[i].length = length } }
    }
    func transpose(_ keys: Int) { let ids = targets, length = pattern?.length ?? 0; editNotes { NoteTools.move(&$0, ids, beats: 0, keys: keys, length: length) } }
}
