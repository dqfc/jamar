// Uses the views as fingers would, checks what happens to the song, and draws them.
import JamarCore
import UIKit

@MainActor func draw(_ view: CanvasView, _ name: String) {
    guard CommandLine.arguments.count > 1 else { return }
    let c = CGContext()
    currentContext = c
    view.draw(view.bounds)
    let size = view.bounds.size
    let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Int(size.width))\" height=\"\(Int(size.height))\">\n\(c.svg)</svg>\n"
    try! svg.write(toFile: CommandLine.arguments[1] + "/\(name).svg", atomically: true, encoding: .utf8)
}
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ what: String, line: Int = #line) { if !ok { failures += 1; print("FAILED (line \(line)): \(what)") } }
@MainActor func drag(_ v: CanvasView, _ points: CGPoint...) -> Bool {
    let taken = v.dragBegan(at: points[0])
    if taken { for p in points { v.dragMoved(to: p) }; v.dragEnded() }
    return taken
}
func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-6 } ?? false }

@MainActor func run() {
    try? FileManager.default.removeItem(at: URL.applicationSupportDirectory)
    try? FileManager.default.removeItem(at: URL.documentsDirectory)
    let studio = Studio()
    check(studio.sounds.catalog.sounds.count > 40, "the catalogue was found")
    check(studio.project.name == "Neon Jam" && studio.project.tracks.count == 5, "the demo opens on the first start")

    // --- the song view ---
    let song = SongCanvasView(studio: studio)
    song.bounds = CGRect(x: 0, y: 0, width: 640, height: 330)
    song.layoutSubviews()
    draw(song, "song")
    song.bounds = CGRect(x: 0, y: 0, width: 1100, height: 420)
    song.layoutSubviews()
    studio.edit { $0.loopOn = true; $0.loopStart = 4; $0.loopEnd = 20 }
    let bass = studio.project.tracks[1], clip = bass.clips[0]
    song.tapped(at: CGPoint(x: song.x(2), y: song.y(row: 1) + 30))
    check(studio.trackID == bass.id && studio.clipID == clip.id, "tapping selects a clip")
    check(drag(song, CGPoint(x: song.x(10), y: song.y(row: 1) + 30), CGPoint(x: song.x(14), y: song.y(row: 1) + 30)), "a selected clip can be dragged")
    check(near(studio.clip?.start, 4), "the clip moved by a bar, now \(studio.clip?.start ?? -1)")
    check(drag(song, CGPoint(x: song.x(36) - 4, y: song.y(row: 1) + 30), CGPoint(x: song.x(20) - 4, y: song.y(row: 1) + 30)), "a clip's end can be dragged")
    check(near(studio.clip?.length, 16), "the clip got shorter, now \(studio.clip?.length ?? -1)")
    check(drag(song, CGPoint(x: song.x(4) + 4, y: song.y(row: 1) + 30), CGPoint(x: song.x(8) + 4, y: song.y(row: 1) + 30)), "a clip's front can be dragged")
    check(near(studio.clip?.start, 8) && near(studio.clip?.offset, 4) && near(studio.clip?.length, 12), "the front was cut off")
    studio.undo(); studio.undo(); studio.undo()
    check(studio.project.tracks[1] == bass, "undo takes all of it back")
    studio.redo(); studio.undo()
    let count = studio.project.tracks[4].clips.count
    song.tapped(at: CGPoint(x: song.x(1), y: song.y(row: 4) + 30))
    check(studio.project.tracks[4].clips.count == count && studio.clipID == nil, "the first tap on an empty place only shows a plus")
    draw(song, "song-wide")
    song.tapped(at: CGPoint(x: song.x(1), y: song.y(row: 4) + 30))
    check(studio.project.tracks[4].clips.count == count + 1 && studio.clip?.start == 0 && studio.clip?.length == 4, "the second tap adds a clip")
    check(!drag(song, CGPoint(x: song.x(18), y: song.y(row: 2) + 30), CGPoint(x: 0, y: 0)), "dragging an unselected clip scrolls")
    check(drag(song, CGPoint(x: song.x(20), y: 10), CGPoint(x: song.x(28), y: 10)) && near(studio.project.loopEnd, 28), "the loop's end can be dragged")
    studio.select(clip: studio.project.tracks[0].clips[0].id, on: studio.project.tracks[0].id)
    song.dragBegan(at: CGPoint(x: song.x(6), y: song.y(row: 0) + 30)) ? () : check(false, "drum clip")
    song.dragMoved(to: CGPoint(x: song.x(6), y: song.y(row: 2) + 30)); song.dragEnded()
    check(studio.trackIndex == 2 && studio.project.tracks[0].clips.count == 3, "a clip can move to another track")
    studio.undo()

    // --- the piano roll ---
    let lead = studio.project.tracks[4]
    studio.select(clip: lead.clips.first { $0.length == 16 }?.id, on: lead.id)
    let roll = PianoRollView(studio: studio)
    // A phone that is turned after opening: the notes have to stay in sight.
    roll.bounds = CGRect(x: 0, y: 0, width: 280, height: 620)
    roll.layoutSubviews()
    roll.bounds = CGRect(x: 0, y: 0, width: 660, height: 300)
    roll.layoutSubviews()
    let sung = studio.pattern!.notes.map(\.key), above = roll.y(row: 127 - sung.max()!), below = roll.y(row: 128 - sung.min()!)
    check(above >= roll.area.minY && below <= roll.area.maxY, "all notes are in sight after turning: \(above) to \(below) in \(roll.area)")
    draw(roll, "roll")
    roll.bounds = CGRect(x: 0, y: 0, width: 1180, height: 560)
    roll.layoutSubviews()
    studio.chosen = Set(studio.pattern!.notes.prefix(3).map(\.id))
    draw(roll, "roll-wide")
    studio.chosen = []
    func at(_ beat: Double, _ key: Int) -> CGPoint { CGPoint(x: roll.x(beat), y: roll.y(row: 127 - key) + roll.rowHeight / 2) }
    let old = studio.pattern!.notes, top = 126 - roll.row(at: roll.area.minY), low = 128 - roll.row(at: roll.area.maxY)
    studio.snap = 0.25; studio.noteLength = 0.5
    roll.tapped(at: at(1.05, 72))
    check(studio.pattern!.notes.count == old.count + 1 && near(studio.pattern!.notes.last?.start, 1) && studio.pattern!.notes.last?.key == 72, "a tap adds a note")
    check(drag(roll, at(1.1, 72), at(1.62, 74)), "a note can be dragged")
    check(near(studio.pattern!.notes.last?.start, 1.5) && studio.pattern!.notes.last?.key == 74, "the note moved, now \(studio.pattern!.notes.last!)")
    check(drag(roll, CGPoint(x: at(2, 74).x - 3, y: at(2, 74).y), at(3, 74)) && near(studio.pattern!.notes.last?.length, 1.5), "its end can be dragged, now \(studio.pattern!.notes.last!)")
    roll.tapped(at: at(1.7, 74)); roll.tapped(at: at(1.7, 74))
    check(studio.pattern!.notes.count == old.count, "tapping a note twice deletes it")
    check(!drag(roll, at(1.1, top), at(2, top - 5)), "dragging an empty place scrolls")
    studio.tool = .select
    check(drag(roll, CGPoint(x: at(0, top).x + 1, y: at(0, top).y), at(16.2, low)) && studio.chosen == Set(old.filter { $0.key <= top }.map(\.id)), "a frame selects notes: \(studio.chosen.count) of \(old.count), keys \(low) to \(top)")
    studio.chosen = []
    studio.transpose(12)
    check(studio.pattern!.notes.map(\.key) == old.map { $0.key + 12 }, "an octave up")
    studio.undo(); studio.chosen = []
    studio.tool = .slice
    let first = old[0]
    check(drag(roll, CGPoint(x: at(0.5, first.key).x, y: at(0, first.key).y - 30), CGPoint(x: at(0.5, first.key).x, y: at(0, first.key).y + 30)), "slicing")
    check(studio.pattern!.notes.count == old.count + 1, "the note was cut in two")
    studio.undo()
    studio.tool = .erase
    check(drag(roll, at(0.1, first.key), at(0.15, first.key)) && studio.pattern!.notes.count == old.count - 1, "erasing")
    studio.undo()
    studio.tool = .paint; studio.noteLength = 0.25
    check(drag(roll, at(0.1, top), at(0.3, top), at(0.6, top), at(0.6, top), at(0.8, top)) && studio.pattern!.notes.count == old.count + 4, "painting, now \(studio.pattern!.notes.count - old.count)")
    studio.undo()
    studio.tool = .draw
    check(drag(roll, CGPoint(x: roll.x(0) + 3, y: roll.bounds.maxY - 40), CGPoint(x: roll.x(0) + 3, y: roll.bounds.maxY - 7)) && studio.pattern!.notes[0].velocity < 10, "velocity")
    studio.undo()
    check(drag(roll, CGPoint(x: roll.x(16), y: 12), CGPoint(x: roll.x(8), y: 12)) && near(studio.pattern?.length, 8), "the pattern's end can be dragged, now \(studio.pattern!.length)")
    studio.undo()
    studio.chosen = []; studio.duplicateNotes()
    check(studio.pattern!.notes.count == old.count * 2 && near(studio.pattern?.length, 32), "repeating all makes the pattern longer")
    studio.undo()
    studio.chosen = Set(old.filter { $0.start < 4 }.map(\.id)); studio.duplicateNotes()
    check(studio.chosen.count == 5 && near(studio.pattern!.notes.first { studio.chosen.contains($0.id) }?.start, 4) && near(studio.pattern?.length, 16), "repeating some")
    studio.undo()
    check(studio.pattern!.notes == old, "undo restored the notes")

    // --- the step sequencer ---
    studio.select(track: studio.project.tracks[0].id)
    studio.select(clip: studio.project.tracks[0].clips[0].id, on: studio.project.tracks[0].id)
    roll.bounds = CGRect(x: 0, y: 0, width: 660, height: 300); roll.layoutSubviews()
    draw(roll, "steps")
    roll.bounds = CGRect(x: 0, y: 0, width: 1180, height: 560); roll.layoutSubviews()
    let beat = studio.pattern!.notes
    func cell(_ step: Int, _ row: Int) -> CGPoint { CGPoint(x: roll.x(Double(step) * 0.25) + 6, y: roll.y(row: row) + 10) }
    let snare = Drums.rows.firstIndex { $0.key == 38 }!
    roll.tapped(at: cell(1, snare))
    check(studio.pattern!.notes.count == beat.count + 1, "a step is set")
    roll.tapped(at: cell(1, snare))
    check(studio.pattern!.notes.count == beat.count, "a step is cleared")
    check(drag(roll, cell(0, 9), cell(1, 9), cell(2, 9), cell(3, 9)) && studio.pattern!.notes.count == beat.count + 4, "steps are painted: \(studio.pattern!.notes.count - beat.count)")
    studio.undo()

    // --- tracks, loops, files ---
    studio.add(DrumLoop.all.first { $0.name == "Amen Break" }!)
    check(studio.pattern?.name == "Amen Break", "a loop is added")
    studio.makeUnique(); studio.duplicateClip(); studio.splitClip(at: studio.clip!.start + 2)
    studio.addTrack(.instrument, instrument: studio.sounds.catalog.instrument("Rave Stab"))
    studio.duplicateTrack(studio.trackID!); studio.moveTrack(studio.trackID!, by: -1); studio.deleteTrack(studio.trackID!)
    check(studio.project.tracks.count == 6, "tracks are added and deleted")
    let plugins = Plugins.all(studio.sounds, added: [])
    check(plugins.map(\.count).allSatisfy { $0 > 5 } && plugins[2].count > 250, "plugins: \(plugins.map(\.count))")
    for plugin in plugins { for group in plugin.groups { check(Set(group.presets).count == group.presets.count, "no preset is listed twice in \(plugin.name), \(group.name)") } }

    let file = URL.documentsDirectory.appendingPathComponent("Test.jamar"), saved = studio.project
    do {
        try studio.store.pack(saved, studio.songID, fonts: [], to: file)
        studio.importFile(file)
        check(studio.message == nil && studio.project.tracks.map(\.name) == saved.tracks.map(\.name), "a project file is read again: \(studio.message ?? "")")
        check(studio.store.list().count == 2, "both songs are listed")
        // As it arrives from another app: a copy in the inbox, perhaps with another name.
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox"), arrived = inbox.appendingPathComponent("Test.jamar.zip")
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: arrived)
        let before = studio.songID, sheets = studio.arrivals
        studio.page = .mixer
        studio.emptyInbox()
        check(studio.songID != before && studio.project.tracks.map(\.name) == saved.tracks.map(\.name) && studio.page == .song && studio.arrivals > sheets, "a file in the inbox is opened")
        check(!FileManager.default.fileExists(atPath: arrived.path), "and its copy is gone")
        let opened = studio.songID
        studio.receive(arrived)
        check(studio.songID == opened && studio.message == nil, "it is not opened twice")
        studio.store.delete(before)
        try Data("nonsense".utf8).write(to: arrived)
        check(!studio.importFile(arrived) && studio.message != nil, "a file of no use is refused with a message")
        try FileManager.default.removeItem(at: arrived)
        let font = Bundle.main.url(forResource: "GeneralUser-GS", withExtension: "sf2")!
        studio.message = nil
        let copy = URL.applicationSupportDirectory.appendingPathComponent("My Font.sf2")
        try FileManager.default.copyItem(at: font, to: copy)
        studio.importFile(copy)
        check(studio.fonts == ["My Font"], "a SoundFont is added")
        try Data("nonsense".utf8).write(to: copy)
        studio.importFile(copy)
        check(studio.fonts == ["My Font"] && studio.message?.contains("not a SoundFont") == true, "a broken SoundFont is refused")
        studio.open(studio.store.list().last!.id)
        check(studio.project.name == "Neon Jam", "a song is opened")
    } catch { check(false, "\(error)") }

    // --- recording, without a clock: the position stays where it was put ---
    studio.create(Templates.empty(name: "Recording", catalog: studio.sounds.catalog))
    studio.select(track: studio.project.tracks[1].id)
    studio.countIn = false
    studio.record()
    check(studio.recording && studio.playing, "recording started")
    var l = [Float](repeating: 0, count: 512), r = l
    func pass(_ seconds: Double) { for _ in 0..<Int(seconds * 44100 / 512) { studio.engine.render(&l, &r, 512) } }
    pass(0.47)                                   // about one beat at 128
    studio.keyDown(40, 90); pass(0.47); studio.keyUp(40)
    pass(2); studio.keyDown(43, 90); pass(0.2); studio.keyUp(43)
    studio.stop()
    check(!studio.recording && studio.project.tracks[1].clips.count == 1, "one clip was recorded")
    check(studio.pattern?.notes.count == 2 && near(studio.pattern?.notes.first?.start, 1) && near(studio.pattern?.length, 8), "with both notes: \(studio.pattern?.notes.map { ($0.start, $0.length, $0.key) } ?? [])")
    studio.undo()
    check(studio.project.tracks[1].clips.isEmpty, "undo removes the recording")
    studio.saveNow(); studio.store.flush()
    print(failures == 0 ? "All checks passed." : "\(failures) checks failed.")
}
MainActor.assumeIsolated { run() }
MainActor.assumeIsolated { exit(failures == 0 ? 0 : 1) }
