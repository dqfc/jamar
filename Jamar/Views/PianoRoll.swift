// The piano roll, and for drums the step sequencer.
//
//   Draw    tap for a note, drag a note to move it, drag its end for its length,
//           tap a note twice to delete it, drag next to the notes to scroll
//   Paint   drag for many notes      Select  drag a frame around notes
//   Erase   wipe over notes          Slice   draw a line through notes
//   With every tool: two fingers scroll and zoom, holding still starts a selection.
import SwiftUI
import UIKit
import JamarCore

final class PianoRollView: CanvasView {
    private enum Drag {
        case none, seek, length, velocity, scrape(on: Bool), erase
        case move(Note, [Note], Set<UUID>, CGPoint), resize(Note, [Note], Set<UUID>, CGPoint)
        case frame(CGPoint, CGPoint, Set<UUID>), slice(CGPoint, CGPoint)
    }
    private var drag = Drag.none
    private var keys: [Int] = []                 // one per row, from the top
    private var drums = false
    private var shown: UUID?                     // the pattern the view was set up for
    private var ready = false
    private var moved = false, sized = CGSize.zero
    private var kept: [Bool: (CGPoint, CGFloat, CGFloat)] = [:]    // scroll and zoom of the piano roll and of the steps
    private var lastTap: (id: UUID, at: Date)?
    private var painted: Set<String> = []
    private var heard: Int?
    private let laneHeight: CGFloat = 66

    private var pattern: Pattern? { studio.pattern }
    private var length: Double { pattern?.length ?? 0 }
    private var grid: Double { studio.snap }
    private var step: Double { studio.snap > 0 ? studio.snap : 0.25 }
    private var color: Int { Theme.track(studio.track?.color ?? 0) }
    private var lane: CGRect { CGRect(x: inset.left, y: bounds.maxY - inset.bottom, width: area.width, height: inset.bottom) }

    override var content: CGSize {
        CGSize(width: CGFloat(length + Double(studio.project.beatsPerBar)) * beatWidth, height: CGFloat(keys.count) * rowHeight)
    }
    override var playheadBeat: Double? { studio.patternBeat }

    // --- setting up ---
    func refresh() {
        let nowDrums = studio.showsDrumGrid
        if nowDrums != drums || !ready {
            if ready { kept[drums] = (scroll, beatWidth, rowHeight) }
            drums = nowDrums
            shown = nil
        }
        if drums {
            var rows = Drums.rows.map(\.key)
            rows += Set(pattern?.notes.map(\.key) ?? []).subtracting(rows).sorted()
            keys = rows
        } else { keys = Array((0...127).reversed()) }
        inset.left = drums ? (bounds.width < 500 ? 78 : 104) : (bounds.width < 500 ? 40 : 56)
        inset.bottom = studio.showsVelocity && bounds.height > 230 ? laneHeight : 0
        rowHeights = drums ? 24...64 : 11...44
        if ready, sized != area.size {
            // Turning the phone or opening the keyboard: start over, or keep the middle once it was moved by hand.
            if moved { scroll.y += (sized.height - area.height) / 2 } else { kept[drums] = nil; shown = nil }
        }
        if bounds.width > 0, let pattern, shown != pattern.id { setUp(pattern) }
        sized = area.size
        clampScroll()
        setNeedsDisplay()
    }
    override func didScroll() { moved = true }
    private func setUp(_ pattern: Pattern) {
        shown = pattern.id
        let used = pattern.notes.map(\.key), low = used.min() ?? 0, high = used.max() ?? 0
        if let (s, w, h) = kept[drums] { scroll = s; beatWidth = w; rowHeight = h } else {
            let bar = CGFloat(studio.project.beatsPerBar)
            beatWidth = drums ? max(64, min(150, area.width / bar)) : max(34, min(90, area.width / (bar * 2)))
            rowHeight = drums ? min(44, max(30, area.height / 9)) : min(bounds.height > 500 ? 20 : 17, max(13, area.height / CGFloat(high - low + 3)))
        }
        ready = true
        scroll.x = 0
        if drums { scroll.y = 0; return }
        // So that the notes are in the middle.
        let middle = used.isEmpty ? (studio.octave + 1) * 12 + 6 : (low + high) / 2
        scroll.y = (CGFloat(127 - middle) + 0.5) * rowHeight - area.height / 2
    }
    override func layoutSubviews() { refresh(); super.layoutSubviews() }

    // --- places ---
    private func key(at y: CGFloat) -> Int? { let r = row(at: y); return keys.indices.contains(r) ? keys[r] : nil }
    private func frame(of n: Note) -> CGRect? {
        guard let row = drums ? keys.firstIndex(of: n.key) : 127 - n.key else { return nil }
        let wide = drums ? step : n.length
        return CGRect(x: x(n.start), y: y(row: row), width: max(4, CGFloat(wide) * beatWidth), height: rowHeight)
    }
    private func hit(_ p: CGPoint) -> Note? {
        guard let notes = pattern?.notes else { return nil }
        if let exact = notes.last(where: { frame(of: $0)?.contains(p) ?? false }) { return exact }
        return drums ? nil : notes.last { (frame(of: $0)?.insetBy(dx: -9, dy: -3).contains(p)) ?? false }
    }
    private func isEnd(_ p: CGPoint, of n: Note) -> Bool {
        guard !drums, let f = frame(of: n) else { return false }
        return p.x > f.maxX - min(16, f.width * 0.35)
    }

    // --- touches ---
    override func tapped(at p: CGPoint) {
        guard let pattern else { return }
        if p.y < inset.top { seek(p); return }
        if p.x < inset.left { if let key = key(at: p.y) { studio.preview([key]) }; return }
        if lane.contains(p) { studio.begin(); setVelocity(p); studio.end(); return }
        let note = hit(p)
        switch studio.tool {
        case .erase:
            if let note { studio.editNotes { $0.removeAll { $0.id == note.id } } }
        case .slice:
            if let note { cut(at: grid > 0 ? NoteTools.snap(beat(at: p.x), min(grid, 0.25)) : beat(at: p.x), [note.id]) }
        case .select:
            if let note { studio.chosen.formSymmetricDifference([note.id]) } else { studio.chosen = [] }
        case .draw, .paint:
            if drums { studio.begin(); painted = []; scrape(p, on: note == nil); studio.end(); return }
            if let note {
                if let last = lastTap, last.id == note.id, Date().timeIntervalSince(last.at) < 0.4 {
                    studio.editNotes { $0.removeAll { $0.id == note.id } }
                    studio.chosen.remove(note.id)
                    tick()
                } else {
                    studio.chosen = studio.chosen == [note.id] ? [] : [note.id]
                    studio.noteLength = note.length; studio.noteVelocity = note.velocity        // the next note is like this one
                    studio.preview([note.key], velocity: note.velocity)
                }
                lastTap = (note.id, Date())
            } else if beat(at: p.x) < pattern.length { studio.chosen = []; add(p) }
        }
    }

    private func add(_ p: CGPoint) {
        guard let root = key(at: p.y) else { return }
        let start = max(0, NoteTools.snapDown(beat(at: p.x), grid))
        guard start < length else { return }
        let notes = NoteTools.chords[studio.chord].keys.map { root + $0 }.filter { $0 <= 127 }
            .map { Note(start: start, length: max(0.0625, studio.noteLength), key: $0, velocity: studio.noteVelocity) }
        studio.editNotes { $0 += notes }
        studio.preview(notes.map(\.key), velocity: studio.noteVelocity)
    }

    override func pressBegan(at p: CGPoint) -> Bool {
        guard area.contains(p), pattern != nil else { return false }
        drag = .frame(p, p, [])
        return true
    }

    override func dragBegan(at p: CGPoint) -> Bool {
        guard let pattern else { return false }
        drag = .none
        if p.y < inset.top {
            if abs(p.x - x(pattern.length)) < 22 { drag = .length; studio.begin() } else { drag = .seek }
            return true
        }
        if p.x < inset.left { return false }
        if lane.contains(p) { drag = .velocity; studio.begin(); return true }
        let note = hit(p)
        switch studio.tool {
        case .erase: drag = .erase; studio.begin()
        case .slice: drag = .slice(p, p)
        case .paint: drag = .scrape(on: drums ? note == nil : true); painted = []; studio.begin()
        case .draw, .select:
            if drums, studio.tool == .draw { drag = .scrape(on: note == nil); painted = []; studio.begin(); return true }
            guard let note, studio.tool == .draw || studio.chosen.contains(note.id) else {
                if studio.tool == .select { drag = .frame(p, p, []); return true }
                return false
            }
            if !studio.chosen.contains(note.id) { studio.chosen = [] }
            let ids = studio.chosen.contains(note.id) ? studio.chosen : [note.id]
            drag = isEnd(p, of: note) ? .resize(note, pattern.notes, ids, p) : .move(note, pattern.notes, ids, p)
            heard = note.key
            studio.begin()
        }
        return true
    }

    override func dragMoved(to p: CGPoint) {
        switch drag {
        case .none: break
        case .seek: seek(p)
        case .length:
            let bar = Double(studio.project.beatsPerBar)
            let wanted = min(256, max(beatWidth > 30 ? 1 : bar, NoteTools.snap(beat(at: p.x), beatWidth > 30 ? 1 : bar)))
            if wanted != length { studio.setPatternLength(wanted) }
        case .velocity: setVelocity(p)
        case .scrape(let on): scrape(p, on: on)
        case .erase:
            if let note = hit(p) { studio.liveNotes { $0.removeAll { $0.id == note.id } }; tick() }
        case .move(let note, let old, let ids, let from):
            let moved = Double((p.x - from.x) / beatWidth)
            let to = grid > 0 && abs(moved) > grid * 0.3 ? NoteTools.snap(note.start + moved, grid) - note.start : grid > 0 ? 0 : moved
            let up = Int(((from.y - p.y) / rowHeight).rounded())
            studio.liveNotes { notes in
                notes = old
                NoteTools.move(&notes, ids, beats: to, keys: drums ? 0 : up, length: length)
            }
            if !drums, let now = pattern?.notes.first(where: { $0.id == note.id })?.key, now != heard { heard = now; studio.preview([now], velocity: note.velocity) }
        case .resize(let note, let old, let ids, let from):
            let end = note.end + Double((p.x - from.x) / beatWidth)
            let least = grid > 0 ? min(grid, note.length) : 0.0625
            let change = max(least, (grid > 0 ? NoteTools.snap(end, grid) : end) - note.start) - note.length
            studio.liveNotes { notes in
                notes = old
                for i in notes.indices where ids.contains(notes[i].id) { notes[i].length = max(min(least, notes[i].length), notes[i].length + change) }
            }
            studio.noteLength = max(0.0625, note.length + change)
        case .frame(let from, _, let had):
            drag = .frame(from, p, had)
            let r = CGRect(x: min(from.x, p.x), y: min(from.y, p.y), width: abs(p.x - from.x), height: abs(p.y - from.y))
            let inside = Set((pattern?.notes ?? []).filter { frame(of: $0)?.intersects(r) ?? false }.map(\.id))
            if inside != studio.chosen { studio.chosen = inside }
            setNeedsDisplay()
        case .slice(let from, _):
            drag = .slice(from, p)
            setNeedsDisplay()
        }
    }

    override func dragEnded() {
        if case .slice(let a, let b) = drag { slice(a, b) }
        drag = .none
        studio.end()
        setNeedsDisplay()
    }

    private func seek(_ p: CGPoint) {
        guard let clip = studio.clip else { return }
        let b = min(length - 0.001, max(0, grid > 0 ? NoteTools.snap(beat(at: p.x), grid) : beat(at: p.x)))
        if studio.patternMode { studio.seek(b); return }
        let to = clip.start + b - clip.offset
        if to >= clip.start, to < clip.end { studio.seek(to) }
    }

    private func setVelocity(_ p: CGPoint) {
        let value = min(127, max(1, Int(127 * (lane.maxY - 6 - p.y) / (lane.height - 14))))
        let notes = (pattern?.notes ?? []).filter { studio.chosen.isEmpty || studio.chosen.contains($0.id) }
        guard let near = notes.map({ abs(x($0.start) + 3 - p.x) }).min(), near < 16 else { return }
        let ids = Set(notes.filter { abs(abs(x($0.start) + 3 - p.x) - near) < 1 }.map(\.id))
        studio.liveNotes { all in for i in all.indices where ids.contains(all[i].id) { all[i].velocity = value } }
        studio.noteVelocity = value
    }

    // Sets or clears the cell under the finger, each only once per drag.
    private func scrape(_ p: CGPoint, on: Bool) {
        guard let key = key(at: p.y), p.x >= inset.left else { return }
        let unit = drums ? step : max(grid > 0 ? grid : 0.0625, studio.noteLength)
        let start = NoteTools.snapDown(beat(at: p.x), unit)
        guard start >= 0, start < length, painted.insert("\(key) \(start)").inserted else { return }
        if on {
            let there = pattern?.notes.contains { $0.key == key && $0.start < start + unit - 1e-6 && (drums ? $0.start >= start - 1e-6 : $0.end > start + 1e-6) } ?? false
            guard !there else { return }
            let note = Note(start: start, length: drums ? min(0.25, step) : unit, key: key, velocity: studio.noteVelocity)
            studio.liveNotes { $0.append(note) }
            studio.preview([key], velocity: note.velocity)
        } else {
            studio.liveNotes { $0.removeAll { $0.key == key && $0.start >= start - 1e-6 && $0.start < start + unit - 1e-6 } }
        }
    }

    private func cut(at beat: Double, _ ids: Set<UUID>) {
        studio.editNotes { notes in
            for i in notes.indices where ids.contains(notes[i].id) && notes[i].start + 0.03 < beat && notes[i].end - 0.03 > beat {
                let rest = Note(start: beat, length: notes[i].end - beat, key: notes[i].key, velocity: notes[i].velocity)
                notes[i].length = beat - notes[i].start
                notes.append(rest)
            }
        }
    }
    // Cuts every note that the line crosses, where it crosses it.
    private func slice(_ a: CGPoint, _ b: CGPoint) {
        guard !drums else { return }
        studio.begin()
        for note in pattern?.notes ?? [] {
            guard let f = frame(of: note), f.midY >= min(a.y, b.y) - rowHeight / 2, f.midY <= max(a.y, b.y) + rowHeight / 2 else { continue }
            let t = abs(b.y - a.y) < 1 ? 0.5 : min(1, max(0, (f.midY - a.y) / (b.y - a.y)))
            let at = beat(at: a.x + (b.x - a.x) * t)
            cut(at: grid > 0 ? NoteTools.snap(at, min(grid, 0.25)) : at, [note.id])
        }
    }

    // --- drawing ---
    override func paint(_ c: CGContext) {
        fill(c, bounds, UIColor(hex: Theme.outside))
        guard let pattern, area.width > 0, area.height > 0 else { return }
        c.saveGState()
        c.clip(to: area)
        if drums { drawSteps(c, pattern) } else { drawRoll(c, pattern) }
        switch drag {
        case .frame(let a, let b, _):
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            fill(c, r, UIColor(hex: Theme.accent, alpha: 0.18))
            c.setStrokeColor(UIColor(hex: Theme.accent).cgColor); c.setLineWidth(1.5); c.stroke(r)
        case .slice(let a, let b):
            c.setStrokeColor(UIColor(hex: Theme.stop).cgColor); c.setLineWidth(2)
            c.move(to: a); c.addLine(to: b); c.strokePath()
        default: break
        }
        c.restoreGState()
        if inset.bottom > 0 { drawLane(c, pattern) }
        drawHead(c, pattern)
        drums ? drawNames(c) : drawKeys(c)
        fill(c, CGRect(x: 0, y: 0, width: inset.left, height: inset.top), UIColor(hex: Theme.line))
    }

    private var rowsInView: Range<Int> {
        let first = max(0, row(at: area.minY)), last = min(keys.count - 1, row(at: area.maxY))
        return first..<max(first, last + 1)
    }

    private func drawRoll(_ c: CGContext, _ pattern: Pattern) {
        let scale = studio.project.scale, end = min(area.maxX, x(pattern.length))
        for r in rowsInView {
            let key = keys[r], f = CGRect(x: area.minX, y: y(row: r), width: max(0, end - area.minX), height: rowHeight)
            fill(c, f, UIColor(hex: isBlackKey(key) ? Theme.blackRow : Theme.whiteRow))
            if scale.name != "None" {
                if !scale.contains(key) { fill(c, f, UIColor(hex: 0x000000, alpha: 0.22)) }
                else if (key - scale.root + 120) % 12 == 0 { fill(c, f, UIColor(hex: color, alpha: 0.10)) }
            }
            fill(c, CGRect(x: f.minX, y: f.maxY - 0.5, width: f.width, height: key % 12 == 0 ? 1.5 : 0.5), UIColor(hex: key % 12 == 0 ? Theme.bar : Theme.beat))
        }
        drawGrid(c, in: CGRect(x: area.minX, y: area.minY, width: end - area.minX, height: area.height), step: grid, until: pattern.length)
        if studio.showsGhosts { drawGhosts(c, pattern) }

        for note in pattern.notes.sorted(by: { $0.start < $1.start }) {
            guard let f = frame(of: note), f.intersects(area) else { continue }
            let picked = studio.chosen.contains(note.id), light = Double(note.velocity) / 127
            let r = CGRect(x: f.minX + 0.5, y: f.minY + 0.5, width: max(3, f.width - 1), height: f.height - 1)
            let shape = UIBezierPath(roundedRect: r, cornerRadius: min(3, r.width / 2)).cgPath
            c.setFillColor((picked ? UIColor.shade(color, 0.6) : UIColor.shade(color, (light - 1) * 0.45)).cgColor)
            c.addPath(shape); c.fillPath()
            // lighter on top, darker where it can be dragged longer
            fill(c, CGRect(x: r.minX + 2, y: r.minY + 1, width: max(0, r.width - 4), height: 1), UIColor(hex: 0xFFFFFF, alpha: 0.35))
            if r.width > 14 { fill(c, CGRect(x: r.maxX - 4, y: r.minY + 3, width: 1.5, height: r.height - 6), UIColor(hex: 0x000000, alpha: 0.35)) }
            c.setStrokeColor((picked ? UIColor.white : UIColor.shade(color, -0.65)).cgColor)
            c.setLineWidth(picked ? 1.5 : 1)
            c.addPath(shape); c.strokePath()
            if r.width > 26, rowHeight >= 14 {
                let size = min(12, rowHeight * 0.62)
                c.saveGState(); c.clip(to: CGRect(x: r.minX, y: r.minY, width: r.width - 6, height: r.height))
                drawText(noteName(note.key), at: CGPoint(x: r.minX + 4, y: r.midY - size * 0.62), size: size, color: UIColor.shade(color, -0.8), bold: true)
                c.restoreGState()
            }
        }
    }

    // The notes of the other tracks at the same place in the song.
    private func drawGhosts(_ c: CGContext, _ pattern: Pattern) {
        guard let clip = studio.clip, let own = studio.trackIndex else { return }
        let song = studio.project, from = clip.start - clip.offset
        for (t, track) in song.tracks.enumerated() where t != own && track.kind == .instrument {
            c.setFillColor(UIColor(hex: Theme.track(track.color), alpha: 0.2).cgColor)
            for other in track.clips where other.end > from && other.start < from + pattern.length {
                for n in song.flatNotes(of: other, track: t) where n.start + n.length > from && n.start < from + pattern.length {
                    let r = CGRect(x: x(n.start - from), y: y(row: 127 - n.key) + 1, width: CGFloat(n.length) * beatWidth, height: rowHeight - 2)
                    if r.intersects(area) { c.fill(r) }
                }
            }
        }
    }

    private func drawSteps(_ c: CGContext, _ pattern: Pattern) {
        let bar = studio.project.beatsPerBar
        var unit = step
        while CGFloat(unit) * beatWidth < 9 { unit *= 2 }
        let first = max(0, Int(beat(at: area.minX) / unit)), last = min(Int((pattern.length / unit).rounded(.up)) - 1, Int(beat(at: area.maxX) / unit))
        for r in rowsInView {
            fill(c, CGRect(x: area.minX, y: y(row: r) + rowHeight - 0.5, width: area.width, height: 0.5), UIColor(hex: Theme.line))
            guard first <= last else { continue }
            for i in first...last {
                let b = Double(i) * unit, odd = Int(b) % bar % 2 == 1
                let cell = CGRect(x: x(b) + 1.5, y: y(row: r) + 3, width: CGFloat(unit) * beatWidth - 3, height: rowHeight - 6)
                c.setFillColor(UIColor(hex: odd ? 0x5C4B4C : 0x4A555F).cgColor)
                c.addPath(UIBezierPath(roundedRect: cell, cornerRadius: min(5, cell.width / 3)).cgPath); c.fillPath()
            }
        }
        for b in stride(from: 0, through: pattern.length, by: Double(bar)) where x(b) >= area.minX {
            fill(c, CGRect(x: x(b) - 1, y: area.minY, width: 2, height: area.height), UIColor(hex: Theme.bar))
        }
        for note in pattern.notes {
            guard let f = frame(of: note), f.intersects(area) else { continue }
            let r = CGRect(x: f.minX + 1.5, y: f.minY + 3, width: max(4, CGFloat(unit) * beatWidth - 3), height: rowHeight - 6)
            let picked = studio.chosen.contains(note.id)
            let shape = UIBezierPath(roundedRect: r, cornerRadius: min(5, r.width / 3)).cgPath
            c.setFillColor(UIColor.shade(color, picked ? 0.6 : (Double(note.velocity) / 127 - 1) * 0.55).cgColor)
            c.addPath(shape); c.fillPath()
            fill(c, CGRect(x: r.minX + 3, y: r.minY + 1.5, width: max(0, r.width - 6), height: 1.5), UIColor(hex: 0xFFFFFF, alpha: 0.4))
            if picked { c.setStrokeColor(UIColor.white.cgColor); c.setLineWidth(1.5); c.addPath(shape); c.strokePath() }
        }
    }

    private func drawLane(_ c: CGContext, _ pattern: Pattern) {
        let r = lane
        fill(c, r, UIColor(hex: Theme.outside))
        c.saveGState()
        c.clip(to: r)
        fill(c, CGRect(x: r.minX, y: r.minY, width: max(0, x(pattern.length) - r.minX), height: r.height), UIColor(hex: Theme.blackRow))
        drawGrid(c, in: CGRect(x: r.minX, y: r.minY, width: min(r.maxX, x(pattern.length)) - r.minX, height: r.height), step: grid, until: pattern.length)
        for note in pattern.notes {
            let at = x(note.start) + 3
            guard at > r.minX - 8, at < r.maxX + 8 else { continue }
            let picked = studio.chosen.contains(note.id), dim = !studio.chosen.isEmpty && !picked
            let tint = picked ? UIColor.white : UIColor(hex: color, alpha: dim ? 0.35 : 1)
            let top = r.maxY - 6 - CGFloat(note.velocity) / 127 * (r.height - 14)
            fill(c, CGRect(x: at - 1, y: top, width: 2, height: r.maxY - top), tint)
            c.setFillColor(tint.cgColor)
            c.fillEllipse(in: CGRect(x: at - 4, y: top - 4, width: 8, height: 8))
        }
        c.restoreGState()
        fill(c, CGRect(x: 0, y: r.minY - 1, width: bounds.width, height: 2), UIColor(hex: Theme.line))
        fill(c, CGRect(x: 0, y: r.minY + 1, width: inset.left, height: r.height), UIColor(hex: Theme.panel))
        drawText(inset.left > 50 ? "Velocity" : "Vel", at: CGPoint(x: 6, y: r.minY + 8), size: 11, color: UIColor(hex: Theme.dim))
    }

    private func drawHead(_ c: CGContext, _ pattern: Pattern) {
        drawRuler(c, end: pattern.length)
        // The end of the pattern, to drag.
        let e = x(pattern.length)
        if e < bounds.maxX + 10 {
            c.setFillColor(UIColor(hex: Theme.go).cgColor)
            c.addPath(UIBezierPath(roundedRect: CGRect(x: e - 4, y: 5, width: 9, height: inset.top - 9), cornerRadius: 3).cgPath); c.fillPath()
            fill(c, CGRect(x: e - 0.5, y: inset.top, width: 1.5, height: area.height), UIColor(hex: Theme.go, alpha: 0.7))
        }
    }

    private func drawKeys(_ c: CGContext) {
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: area.minY, width: inset.left, height: area.height))
        let w = inset.left
        fill(c, CGRect(x: 0, y: area.minY, width: w, height: area.height), UIColor(hex: 0xDDE2E6))
        for r in rowsInView {
            let key = keys[r], top = y(row: r)
            if isBlackKey(key) {
                fill(c, CGRect(x: 0, y: top + rowHeight / 2 - 0.5, width: w, height: 1), UIColor(hex: 0x9AA3AB))
                fill(c, CGRect(x: 0, y: top, width: w * 0.6, height: rowHeight), UIColor(hex: 0x1D2125))
                fill(c, CGRect(x: 0, y: top + 1, width: w * 0.6 - 3, height: max(1, rowHeight - 4)), UIColor(hex: 0x3A4148))
            } else {
                if [0, 5].contains(key % 12) { fill(c, CGRect(x: 0, y: top + rowHeight - 0.5, width: w, height: 1), UIColor(hex: 0x9AA3AB)) }
                let size = min(11, rowHeight * 0.62)
                if key % 12 == 0 {
                    fill(c, CGRect(x: w - 26, y: top + 1, width: 26, height: rowHeight - 2), UIColor(hex: Theme.accent, alpha: 0.45))
                    drawText(noteName(key), at: CGPoint(x: w - 22, y: top + rowHeight / 2 - size * 0.62), size: size, color: UIColor(hex: 0x1D2125), bold: true)
                } else if rowHeight >= 22 {
                    drawText(noteName(key), at: CGPoint(x: w - 22, y: top + rowHeight / 2 - size * 0.62), size: size, color: UIColor(hex: 0x7B858E))
                }
            }
        }
        fill(c, CGRect(x: w - 1.5, y: area.minY, width: 1.5, height: area.height), UIColor(hex: Theme.line))
        c.restoreGState()
    }

    private func drawNames(_ c: CGContext) {
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: area.minY, width: inset.left, height: area.height))
        fill(c, CGRect(x: 0, y: area.minY, width: inset.left, height: area.height), UIColor(hex: Theme.panel))
        for r in rowsInView {
            let box = CGRect(x: 4, y: y(row: r) + 3, width: inset.left - 8, height: rowHeight - 6)
            c.setFillColor(UIColor(hex: Theme.raised).cgColor)
            c.addPath(UIBezierPath(roundedRect: box, cornerRadius: 5).cgPath); c.fillPath()
            c.saveGState(); c.clip(to: box)
            let size: CGFloat = inset.left > 90 ? 12 : 11
            drawText(Drums.name(keys[r]), at: CGPoint(x: box.minX + 6, y: box.midY - size * 0.62), size: size, color: UIColor(hex: Theme.text), bold: true)
            c.restoreGState()
        }
        c.restoreGState()
    }
}

// Everything the view depends on. SwiftUI calls update when one of it changes.
struct PianoRoll: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        Host(studio: studio, stamp: Stamp(song: studio.project, track: studio.trackID, clip: studio.clipID, chosen: studio.chosen, snap: studio.snap,
                                          velocity: studio.showsVelocity, ghosts: studio.showsGhosts, grid: studio.drumGrid))
            .accessibilityLabel(studio.showsDrumGrid ? "Step sequencer" : "Piano roll")
    }
    struct Stamp: Equatable {
        var song: Project, track: UUID?, clip: UUID?, chosen: Set<UUID>, snap: Double, velocity: Bool, ghosts: Bool, grid: Bool
    }
    struct Host: UIViewRepresentable {
        let studio: Studio, stamp: Stamp
        func makeUIView(context: Context) -> PianoRollView { PianoRollView(studio: studio) }
        func updateUIView(_ view: PianoRollView, context: Context) { view.refresh() }
    }
}
