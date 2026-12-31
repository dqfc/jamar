// The timeline of the song view: clips on tracks. The track headers next to it
// are SwiftUI (TrackList.swift) and scroll along through studio.trackScroll.
import SwiftUI
import UIKit
import JamarCore

final class SongCanvasView: CanvasView {
    static let trackHeight: CGFloat = 64, rulerHeight: CGFloat = 28

    private enum Drag {
        case none, seek, loopStart, loopEnd
        case move(Clip, Int, CGPoint), trim(Clip, CGPoint), front(Clip, CGPoint)
    }
    private var drag = Drag.none
    private var place: (track: UUID, beat: Double)?        // where a tap would add a clip
    private var fitted = false

    override init(studio: Studio) {
        super.init(studio: studio)
        inset.top = Self.rulerHeight
        rowHeight = Self.trackHeight
        rowHeights = rowHeight...rowHeight
        beatWidths = 2...120
        beatWidth = 14
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private var song: Project { studio.project }
    private var bar: Double { Double(song.beatsPerBar) }
    // As fine as makes sense at this zoom.
    private var grid: Double { beatWidth > 60 ? 0.25 : beatWidth > 11 ? 1 : bar }

    override var content: CGSize {
        CGSize(width: max(CGFloat(song.end + bar * 16) * beatWidth, area.width), height: CGFloat(song.tracks.count) * rowHeight + 70)
    }
    override var playheadBeat: Double? { studio.patternMode ? nil : studio.levels.position }
    override func didScroll() { if studio.trackScroll != scroll.y { studio.trackScroll = scroll.y } }

    func refresh() {
        if !fitted, bounds.width > 0 { fitted = true; beatWidth = max(8, min(26, bounds.width / 40)) }
        scroll.y = studio.trackScroll
        if let p = place, !song.tracks.contains(where: { $0.id == p.track }) { place = nil }
        clampScroll()
        setNeedsDisplay()
    }
    override func layoutSubviews() { refresh(); super.layoutSubviews() }

    private func frame(_ clip: Clip, row: Int) -> CGRect {
        CGRect(x: x(clip.start), y: y(row: row) + 2, width: max(5, CGFloat(clip.length) * beatWidth), height: rowHeight - 4)
    }
    private func hit(_ p: CGPoint) -> (row: Int, clip: Clip)? {
        let r = row(at: p.y)
        guard song.tracks.indices.contains(r) else { return nil }
        let near = song.tracks[r].clips.first { $0.id == studio.clipID && frame($0, row: r).insetBy(dx: -12, dy: 0).contains(p) }
        guard let clip = near ?? song.tracks[r].clips.last(where: { frame($0, row: r).contains(p) }) else { return nil }
        return (r, clip)
    }

    // --- touches ---
    override func tapped(at p: CGPoint) {
        if p.y < inset.top { studio.seek(NoteTools.snap(beat(at: p.x), grid)); return }
        if let (r, clip) = hit(p) {
            place = nil
            if clip.id == studio.clipID, clip.pattern != nil { studio.page = .notes }        // the second tap opens it
            studio.select(clip: clip.id, on: song.tracks[r].id)
            return
        }
        let r = row(at: p.y)
        guard song.tracks.indices.contains(r) else { place = nil; setNeedsDisplay(); return }
        let track = song.tracks[r], b = beat(at: p.x)
        if let there = place, there.track == track.id, b >= there.beat, b < there.beat + bar {
            place = nil
            studio.addClip(on: track.id, at: b)
            tick()
        } else {
            studio.select(clip: nil, on: track.id)
            place = track.kind == .audio ? nil : (track.id, NoteTools.snapDown(b, bar))
            setNeedsDisplay()
        }
    }

    override func pressBegan(at p: CGPoint) -> Bool {
        guard p.y > inset.top, let (r, clip) = hit(p) else { return false }
        studio.select(clip: clip.id, on: song.tracks[r].id)
        drag = .move(clip, r, p)
        studio.begin()
        return true
    }

    override func dragBegan(at p: CGPoint) -> Bool {
        drag = .none
        if p.y < inset.top {
            if song.loopOn, abs(p.x - x(song.loopEnd)) < 20 { drag = .loopEnd; studio.begin() }
            else if song.loopOn, abs(p.x - x(song.loopStart)) < 20 { drag = .loopStart; studio.begin() }
            else { drag = .seek }
            return true
        }
        guard let (r, clip) = hit(p), clip.id == studio.clipID else { return false }
        let f = frame(clip, row: r), edge = min(18, f.width * 0.3)
        drag = p.x > f.maxX - edge ? .trim(clip, p) : p.x < f.minX + edge ? .front(clip, p) : .move(clip, r, p)
        studio.begin()
        return true
    }

    override func dragMoved(to p: CGPoint) {
        switch drag {
        case .none: break
        case .seek: studio.seek(NoteTools.snap(beat(at: p.x), grid))
        case .loopStart: studio.live { $0.loopStart = max(0, min($0.loopEnd - grid, NoteTools.snap(beat(at: p.x), grid))) }
        case .loopEnd: studio.live { $0.loopEnd = max($0.loopStart + grid, NoteTools.snap(beat(at: p.x), grid)) }
        case .move(let clip, let from, let at):
            let start = max(0, NoteTools.snap(clip.start + Double((p.x - at.x) / beatWidth), grid))
            let row = min(song.tracks.count - 1, max(0, from + Int(((p.y - at.y) / rowHeight).rounded())))
            let fits = (song.tracks[row].kind == .audio) == (clip.audio != nil)
            guard let now = song.tracks.firstIndex(where: { $0.clips.contains { $0.id == clip.id } }) else { return }
            var moved = clip
            moved.start = start
            let to = fits ? row : now
            studio.live { p in
                p.tracks[now].clips.removeAll { $0.id == clip.id }
                p.tracks[to].clips.append(moved)
            }
            if to != now { studio.select(clip: clip.id, on: song.tracks[to].id) }
        case .trim(let clip, let at):
            let end = NoteTools.snap(clip.end + Double((p.x - at.x) / beatWidth), grid)
            var length = max(min(grid, clip.length), end - clip.start)
            if let audio = clip.audio { length = min(length, audio.seconds * song.tempo / 60 - clip.offset) }
            studio.live { $0.change(clip.id) { $0.length = length } }
        case .front(let clip, let at):
            var start = NoteTools.snap(clip.start + Double((p.x - at.x) / beatWidth), grid)
            start = min(clip.end - min(grid, clip.length), max(0, max(start, clip.start - clip.offset)))
            studio.live { $0.change(clip.id) { $0.start = start; $0.length = clip.end - start; $0.offset = clip.offset + start - clip.start } }
        }
    }
    override func dragEnded() { drag = .none; studio.end() }

    // --- drawing ---
    override func paint(_ c: CGContext) {
        fill(c, bounds, UIColor(hex: Theme.outside))
        guard area.width > 0 else { return }
        c.saveGState()
        c.clip(to: area)
        for (r, track) in song.tracks.enumerated() {
            let f = CGRect(x: 0, y: y(row: r), width: bounds.width, height: rowHeight)
            guard f.intersects(area) else { continue }
            fill(c, f, UIColor(hex: track.id == studio.trackID ? 0x3D4951 : Theme.blackRow))
        }
        let bottom = min(area.maxY, y(row: song.tracks.count))
        if bottom > area.minY { drawGrid(c, in: CGRect(x: 0, y: area.minY, width: bounds.width, height: bottom - area.minY), step: max(1, grid), until: .infinity) }
        for (r, track) in song.tracks.enumerated() {
            let top = y(row: r)
            guard top < area.maxY, top + rowHeight > area.minY else { continue }
            fill(c, CGRect(x: 0, y: top + rowHeight - 1, width: bounds.width, height: 1), UIColor(hex: Theme.line))
            let heard = song.isHeard(track)
            for clip in track.clips where x(clip.end) > 0 && x(clip.start) < bounds.maxX { draw(c, clip, track, frame(clip, row: r), heard) }
            if let place, place.track == track.id { drawPlace(c, place.beat, r, track) }
        }
        if song.loopOn {
            for (a, b) in [(-CGFloat.greatestFiniteMagnitude, x(song.loopStart)), (x(song.loopEnd), CGFloat.greatestFiniteMagnitude)] {
                let l = max(0, a), r = min(bounds.maxX, b)
                if r > l { fill(c, CGRect(x: l, y: area.minY, width: r - l, height: area.height), UIColor(hex: 0x000000, alpha: 0.2)) }
            }
        }
        c.restoreGState()
        drawRuler(c, end: .infinity)
        if song.loopOn {
            let l = x(song.loopStart), r = x(song.loopEnd)
            c.setFillColor(UIColor(hex: Theme.go, alpha: 0.35).cgColor)
            c.addPath(UIBezierPath(roundedRect: CGRect(x: l, y: 2, width: r - l, height: inset.top - 6), cornerRadius: 4).cgPath); c.fillPath()
            for e in [l, r - 5] { fill(c, CGRect(x: e, y: 2, width: 5, height: inset.top - 6), UIColor(hex: Theme.go)) }
        }
    }

    private func drawPlace(_ c: CGContext, _ b: Double, _ r: Int, _ track: Track) {
        let f = CGRect(x: x(b) + 1, y: y(row: r) + 3, width: CGFloat(bar) * beatWidth - 2, height: rowHeight - 6)
        c.setStrokeColor(UIColor(hex: Theme.track(track.color)).cgColor); c.setLineWidth(1.5)
        c.addPath(UIBezierPath(roundedRect: f, cornerRadius: 5).cgPath); c.strokePath()
        for plus in [CGRect(x: f.midX - 8, y: f.midY - 1, width: 16, height: 2), CGRect(x: f.midX - 1, y: f.midY - 8, width: 2, height: 16)] {
            fill(c, plus, UIColor(hex: Theme.track(track.color)))
        }
    }

    private func draw(_ c: CGContext, _ clip: Clip, _ track: Track, _ f: CGRect, _ heard: Bool) {
        let color = Theme.track(track.color), picked = clip.id == studio.clipID, head: CGFloat = 16
        let r = CGRect(x: f.minX + 0.5, y: f.minY, width: max(3, f.width - 1), height: f.height)
        let shape = UIBezierPath(roundedRect: r, cornerRadius: min(5, r.width / 3)).cgPath
        c.saveGState()
        c.addPath(shape); c.clip()
        fill(c, r, UIColor.shade(color, heard ? -0.62 : -0.78))
        fill(c, CGRect(x: r.minX, y: r.minY, width: r.width, height: head), UIColor.shade(color, heard ? 0 : -0.45))
        let ink = UIColor.shade(color, heard ? 0.1 : -0.45)
        let inner = CGRect(x: r.minX, y: r.minY + head + 3, width: r.width, height: r.height - head - 6)
        var name = ""
        if let pattern = song.pattern(clip.pattern) {
            name = pattern.name + (song.uses(of: pattern.id) > 1 ? "" : " •")          // a dot: only used here
            drawNotes(c, clip, pattern, track, inner, ink)
        } else if let audio = clip.audio {
            name = audio.name
            drawWave(c, clip, audio, inner, ink)
        }
        if r.width > 24 {
            let left = max(r.minX, 0)
            drawText(name, at: CGPoint(x: left + 5, y: r.minY + 1.5), size: 11, color: UIColor.shade(color, -0.8), bold: true)
        }
        c.restoreGState()
        if picked {
            c.setStrokeColor(UIColor.white.cgColor); c.setLineWidth(2)
            c.addPath(shape); c.strokePath()
            if r.width > 30 { for e in [r.minX + 5, r.maxX - 8] { fill(c, CGRect(x: e, y: r.midY - 2, width: 3, height: 16), UIColor(hex: 0xFFFFFF, alpha: 0.85)) } }
        }
    }

    private func drawNotes(_ c: CGContext, _ clip: Clip, _ pattern: Pattern, _ track: Track, _ r: CGRect, _ ink: UIColor) {
        guard !pattern.notes.isEmpty else { return }
        let used = pattern.notes.map(\.key), low = used.min()!, high = used.max()!
        let rows = Set(used).sorted()                       // drums: only the rows in use
        let span = CGFloat(track.kind == .drums ? rows.count : max(12, high - low + 1)), h = max(1.5, min(5, r.height / span))
        c.setFillColor(ink.cgColor)
        var origin = clip.start - clip.offset.truncatingRemainder(dividingBy: pattern.length)
        while origin < clip.end - 1e-6 {
            let from = x(origin)
            if from > bounds.maxX { break }
            if x(origin + pattern.length) > 0 {
                for n in pattern.notes {
                    let at = origin + n.start
                    if at < clip.start - 1e-6 || at >= clip.end { continue }
                    let level = track.kind == .drums ? CGFloat(rows.firstIndex(of: n.key)!) : CGFloat(n.key - low) + (span - CGFloat(high - low + 1)) / 2
                    let place = r.maxY - h - level / max(1, span - 1) * (r.height - h)
                    let wide = track.kind == .drums ? max(1.5, min(4, beatWidth * 0.16)) : max(1.5, CGFloat(min(n.length, clip.end - at)) * beatWidth - 0.5)
                    c.fill(CGRect(x: x(at), y: place, width: wide, height: h))
                }
                if origin > clip.start { fill(c, CGRect(x: from - 0.5, y: r.minY - 3, width: 1, height: r.height + 6), UIColor(hex: 0x000000, alpha: 0.35)); c.setFillColor(ink.cgColor) }
            }
            origin += pattern.length
        }
    }

    private func drawWave(_ c: CGContext, _ clip: Clip, _ audio: AudioRef, _ r: CGRect, _ ink: UIColor) {
        guard let sample = studio.sounds.loaded(audio.file) else { return }
        let perPoint = 60 / song.tempo / Double(beatWidth) * 100         // peaks per point
        let first = clip.offset * 60 / song.tempo * 100
        c.setFillColor(ink.cgColor)
        var at = max(0, r.minX)
        while at < min(bounds.maxX, r.maxX) {
            let from = first + Double(at - r.minX) * perPoint, a = Int(from), b = max(a + 1, Int(from + 2 * perPoint))
            if a >= sample.peaks.count { break }
            let top = CGFloat(sample.peaks[a..<min(b, sample.peaks.count)].max() ?? 0) * r.height
            c.fill(CGRect(x: at, y: r.midY - top / 2, width: 1.5, height: max(1, top)))
            at += 2
        }
    }
}

struct SongCanvas: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        Host(studio: studio, stamp: Stamp(song: studio.project, track: studio.trackID, clip: studio.clipID, scroll: studio.trackScroll,
                                          recordings: studio.recordingsChanged, mode: studio.patternMode))
            .accessibilityLabel("Song timeline")
    }
    struct Stamp: Equatable { var song: Project, track: UUID?, clip: UUID?, scroll: CGFloat, recordings: Int, mode: Bool }
    struct Host: UIViewRepresentable {
        let studio: Studio, stamp: Stamp
        func makeUIView(context: Context) -> SongCanvasView { SongCanvasView(studio: studio) }
        func updateUIView(_ view: SongCanvasView, context: Context) { view.refresh() }
    }
}
