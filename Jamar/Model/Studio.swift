// The state of the app: the open song, what is selected, undo and playback.
// Views read it, and change the song only through its functions.
import Foundation
import Observation
import JamarCore

enum Page: String { case song, notes, mixer }

enum Tool: String, CaseIterable {
    case draw, paint, select, erase, slice
    var icon: String {
        switch self {
        case .draw: "pencil"
        case .paint: "paintbrush.fill"
        case .select: "rectangle.dashed"
        case .erase: "eraser.fill"
        case .slice: "scissors"
        }
    }
    var name: String { rawValue.capitalized }
}

// Changes many times a second, so it is kept apart from the rest.
@Observable final class Levels {
    var position = 0.0                           // of the engine, in beats
    var tracks = [Float](repeating: 0, count: Project.maxTracks)
    var left: Float = 0
    var right: Float = 0
}

@Observable final class Studio {
    // --- the song ---
    private(set) var project: Project { didSet { engineBehind = true } }
    private(set) var songID = ""
    private(set) var canUndo = false
    private(set) var canRedo = false

    // --- what is shown and selected ---
    var page = Page.song
    private(set) var trackID: UUID?
    private(set) var clipID: UUID?
    var chosen: Set<UUID> = []                   // notes
    var tool = Tool.draw
    var snap = 0.25                              // in beats, 0 is off
    var chord = 0                                // index in NoteTools.chords
    var noteLength = 0.25
    var noteVelocity = 100
    var showsKeys = false
    var showsVelocity = true
    var showsGhosts = true
    var drumGrid = true                          // the step sequencer instead of the piano roll, for drums
    var trackScroll: CGFloat = 0
    var octave = 4
    var message: String?                         // shown as an alert

    // --- transport ---
    private(set) var playing = false
    private(set) var recording = false
    var patternMode = false { didSet { if patternMode != oldValue { modeChanged() } } }
    var metronome = false { didSet { engine.setMetronome(metronome || (recording && countIn)) } }
    var countIn = true
    var recordSnap = true
    @ObservationIgnored let levels = Levels()

    // --- the machinery ---
    @ObservationIgnored let sounds = SoundLibrary()
    @ObservationIgnored let store = SongStore()
    @ObservationIgnored let host = AudioHost()
    @ObservationIgnored private let live: LiveSounds
    @ObservationIgnored private var clock: FrameClock?
    @ObservationIgnored private var engineBehind = true
    @ObservationIgnored private var undoStack: [Project] = []
    @ObservationIgnored private var redoStack: [Project] = []
    @ObservationIgnored private var before: Project?
    @ObservationIgnored private var saveAt: Date?
    @ObservationIgnored private var playedFrom = 0.0
    @ObservationIgnored private var previews: [(key: Int, off: Date)] = []
    @ObservationIgnored var clipboard: [Note] = []
    @ObservationIgnored var take = Take()
    @ObservationIgnored let microphone = Microphone()
    var engine: Engine { host.engine }

    init() {
        live = LiveSounds(sounds)
        project = Project(name: "")
        host.interrupted = { [weak self] in self?.stop() }
        let last = UserDefaults.standard.string(forKey: "song")
        if let last, let song = try? store.load(last) { show(song, last) }
        else if let first = store.list().first, let song = try? store.load(first.id) { show(song, first.id) }
        else { create(Templates.demo(catalog: sounds.catalog)) }
    }

    func wake() {
        host.start()
        if let failure = host.failure { message = "There is no sound right now. \(failure)" }
        guard clock == nil else { return }
        clock = FrameClock { [weak self] _ in self?.frame() }
    }
    func sleep() {
        saveNow()
        if !playing { host.pause(); clock?.stop(); clock = nil }
    }

    // Once per screen frame.
    private func frame() {
        if engineBehind { sendToEngine() }
        let now = Date()
        while let i = previews.firstIndex(where: { $0.off <= now }) { engine.noteOff(previews.remove(at: i).key, track: previewTrack) }
        if playing, !engine.isPlaying, now.timeIntervalSince(startedAt) > 0.3 { finished() }

        let p = engine.position
        if p != levels.position { levels.position = p }
        func fall(_ old: Float, _ new: Float) -> Float { let v = max(new, old * 0.86); return v < 0.001 ? 0 : v }
        let m = engine.meter(), l = fall(levels.left, m.left), r = fall(levels.right, m.right)
        if l != levels.left { levels.left = l }
        if r != levels.right { levels.right = r }
        var tracks = levels.tracks
        for i in project.tracks.indices { let t = engine.meter(i); tracks[i] = fall(tracks[i], max(t.left, t.right)) }
        if tracks != levels.tracks { levels.tracks = tracks }
        if let at = saveAt, at <= now { saveNow() }
        engine.collect()
    }

    // --- songs ---
    private func show(_ song: Project, _ id: String) {
        stop()
        host.engine.allNotesOff()
        songID = id
        UserDefaults.standard.set(id, forKey: "song")
        undoStack = []; redoStack = []; updateUndo()
        chosen = []; take = Take(); trackScroll = 0
        sounds.use(audioIn: store.audio(id))
        project = song
        trackID = nil; clipID = nil
        if patternMode { patternMode = false }
        select(track: song.tracks.first?.id)
        seek(0)
        loadRecordings()
    }

    // Reads recordings in the background; long ones take a moment.
    func loadRecordings() {
        let files = Set(project.tracks.flatMap(\.clips).compactMap(\.audio?.file)).filter { sounds.loaded($0) == nil }
        guard !files.isEmpty else { return }
        let library = sounds
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let missing = files.filter { library.audio(named: $0) == nil }
            DispatchQueue.main.async { [weak self] in self?.recordingsRead(missing: missing.count) }
        }
    }
    private func recordingsRead(missing: Int) {
        recordingsChanged += 1
        resend = true
        engineBehind = true
        if missing > 0 { message = "Some recordings of this song could not be read (\(missing))." }
    }
    var recordingsChanged = 0
    @ObservationIgnored private var resend = false

    func open(_ id: String) {
        saveNow()
        do { show(try store.load(id), id) } catch { message = "This song cannot be opened. \(error.localizedDescription)" }
    }
    func create(_ song: Project) {
        saveNow()
        do { show(song, try store.create(song)) } catch { message = "The song could not be created. \(error.localizedDescription)" }
    }
    func rename(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { edit { $0.name = name } }
    }

    func saveNow() {
        saveAt = nil
        guard !songID.isEmpty else { return }
        store.save(project, songID) { [weak self] why in
            DispatchQueue.main.async { [weak self] in self?.message = "The song could not be saved. \(why)" }
        }
    }

    // A file that another app handed over, such as one tapped in Files. iOS puts a copy
    // into Documents/Inbox; the app opens it, shows the result and throws the copy away.
    func receive(_ url: URL) {
        let inbox = url.deletingLastPathComponent().lastPathComponent == "Inbox"
        if inbox, !FileManager.default.fileExists(atPath: url.path) { return }       // emptyInbox was faster
        arrivals += 1
        if importFile(url) { page = .song }
        if inbox { try? FileManager.default.removeItem(at: url) }
        guard let said = message else { return }
        // An alert is lost if it appears while a sheet is closing.
        message = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.message = said }
    }
    private(set) var arrivals = 0                // sheets close when this changes

    // In case iOS opened the app but did not say which file it was for.
    func emptyInbox() {
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        for name in ((try? FileManager.default.contentsOfDirectory(atPath: inbox.path)) ?? []).sorted() where !name.hasPrefix(".") { receive(inbox.appending(path: name)) }
    }

    // Goes by what is in the file, because other apps may change its name, for example to "Song.jamar.zip".
    private static func kind(of url: URL) -> String {
        let file = try? FileHandle(forReadingFrom: url)
        defer { try? file?.close() }
        let start = [UInt8]((try? file?.read(upToCount: 12)) ?? Data())
        if start.starts(with: Array("PK".utf8)) { return "jamar" }
        if start.starts(with: Array("MThd".utf8)) { return "mid" }
        if start.starts(with: Array("RIFF".utf8)), start.suffix(4).elementsEqual("sfbk".utf8) { return url.pathExtension.lowercased() == "sf3" ? "sf3" : "sf2" }
        return url.pathExtension.lowercased()
    }

    // True if it is now part of a song. If not, there is a message about it.
    @discardableResult func importFile(_ url: URL) -> Bool {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        do {
            let kind = Self.kind(of: url)
            switch kind {
            case "jamar":
                saveNow()
                let id = try store.unpack(url, into: sounds)
                soundsChanged()
                show(try store.load(id), id)
            case "sf2", "sf3":
                let font = try sounds.add(Data(contentsOf: url, options: .mappedIfSafe), name: name, type: kind)
                soundsChanged()
                message = "“\(font)” was added. You find it with the other instruments."
                return false
            case "mid", "midi":
                create(try MIDIFile.project(from: Data(contentsOf: url), name: name))
            default:
                try addRecording(from: url, name: name)
            }
            return true
        } catch { message = error.localizedDescription; return false }
    }

    private(set) var fonts: [String] = []
    func soundsChanged() { fonts = sounds.added(); engine.forgetInstruments(); engineBehind = true }

    // --- changing the song ---
    // A single change, as one step of undo.
    func edit(_ change: (inout Project) -> Void) { begin(); live(change); end() }

    // A change that goes on while a finger moves: begin, any number of live, end.
    func begin() { if before == nil { before = project } }
    // The change is made to a copy, so it may read the song while it runs.
    func live(_ change: (inout Project) -> Void) { var copy = project; change(&copy); project = copy }
    func end() {
        guard let old = before else { return }
        before = nil
        guard old != project else { return }
        undoStack.append(old)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack = []
        updateUndo()
        saveAt = Date().addingTimeInterval(1.5)
    }
    func undo() { step(\.undoStack, \.redoStack) }
    func redo() { step(\.redoStack, \.undoStack) }
    private func step(_ from: ReferenceWritableKeyPath<Studio, [Project]>, _ to: ReferenceWritableKeyPath<Studio, [Project]>) {
        end()
        guard !recording, let next = self[keyPath: from].popLast() else { return }
        self[keyPath: to].append(project)
        project = next
        updateUndo()
        reselect()
        loadRecordings()
        saveAt = Date().addingTimeInterval(1.5)
    }
    private func updateUndo() { canUndo = !undoStack.isEmpty; canRedo = !redoStack.isEmpty }

    // Lets go of what no longer exists.
    private func reselect() {
        if trackIndex == nil { trackID = project.tracks.first?.id }
        if clip == nil { clipID = nearestClip() }
        chosen.formIntersection(pattern?.notes.map(\.id) ?? [])
        if patternMode, pattern == nil { patternMode = false }
    }

    // --- selection ---
    var trackIndex: Int? { project.tracks.firstIndex { $0.id == trackID } }
    var track: Track? { trackIndex.map { project.tracks[$0] } }
    var clip: Clip? { track?.clips.first { $0.id == clipID } }
    var pattern: Pattern? { project.pattern(clip?.pattern) }
    var showsDrumGrid: Bool { track?.kind == .drums && drumGrid }

    private func nearestClip() -> UUID? {
        guard let clips = track?.clips, !clips.isEmpty else { return nil }
        let p = patternMode ? 0 : levels.position
        return (clips.first { $0.start <= p && p < $0.end } ?? clips.min { abs($0.start - p) < abs($1.start - p) })?.id
    }
    func select(track id: UUID?) {
        guard id != trackID else { return }
        trackID = id
        chosen = []
        selectionChanged { clipID = nearestClip() }
    }
    func select(clip id: UUID?, on track: UUID) {
        guard id != clipID || track != trackID else { return }
        chosen = []
        selectionChanged { trackID = track; clipID = id }
    }
    private func selectionChanged(_ body: () -> Void) {
        let old = clip?.pattern
        body()
        if patternMode, clip?.pattern != old {
            if clip?.pattern == nil { patternMode = false } else { engineBehind = true; engine.seek(to: 0) }
        }
    }

    // --- playback ---
    private var startedAt: Date { started }
    @ObservationIgnored private var started = Date.distantPast

    // In pattern mode, only the open pattern plays, over and over.
    private func sendToEngine() {
        engineBehind = false
        if resend { resend = false; engine.update(Project(name: ""), sounds: live) }       // makes it look at everything again
        var p = project
        if let loop = trying {
            let pattern = loop.pattern()
            var t = Track(name: "", kind: .drums, color: 0, instrument: track?.kind == .drums ? track?.instrument : .kit)
            t.clips = [Clip(start: 0, length: pattern.length, pattern: pattern.id)]
            p = Project(name: "")
            p.tempo = loop.tempo; p.patterns = [pattern]; p.tracks = [t]
            p.loopOn = true; p.loopEnd = pattern.length
        } else if patternMode, let t = trackIndex, let pattern {
            for i in p.tracks.indices { p.tracks[i].clips = []; p.tracks[i].solo = i == t }
            p.tracks[t].clips = [Clip(start: 0, length: pattern.length, pattern: pattern.id)]
            p.loopOn = true; p.loopStart = 0; p.loopEnd = pattern.length
        }
        if recording, track?.kind == .audio { p.loopOn = false }
        engine.update(p, sounds: live, playToEnd: !recording)
    }

    // Listening to a drum loop before it is added.
    private(set) var trying: DrumLoop?
    func tryOut(_ loop: DrumLoop?) {
        if playing { stop() }
        if trying != nil { engine.stop() }
        trying = loop
        sendToEngine()
        if loop != nil { host.start(); engine.play(from: 0) } else { seek(playedFrom) }
    }

    func toggle() { playing ? stop() : play() }
    func play() {
        if trying != nil { tryOut(nil) }
        host.start()
        if let failure = host.failure { message = "Sound could not be started. \(failure)"; return }
        sendToEngine()
        var from = engine.position
        if patternMode { from = from < (pattern?.length ?? 0) ? max(0, from) : 0 }
        else if project.loopOn, from >= project.loopEnd { from = project.loopStart }
        else if from >= project.bars(project.end) - 0.01, !recording { from = 0 }
        playedFrom = from
        started = Date()
        playing = true
        engine.play(from: from, countIn: recording && countIn ? Double(project.beatsPerBar) : 0)
    }
    func stop() {
        guard playing else { return }
        let end = engine.position
        engine.stop()
        if recording { finishRecording(at: end) }
        playing = false
    }
    private func finished() {                    // the song is over
        if recording { finishRecording(at: engine.position) }
        playing = false
        seek(playedFrom)
    }
    func seek(_ beat: Double) { engine.seek(to: max(0, beat)); levels.position = max(0, beat) }
    func rewind() { seek(!patternMode && project.loopOn && levels.position > project.loopStart + 0.01 ? project.loopStart : 0) }

    private func modeChanged() {
        if patternMode, pattern == nil { patternMode = false; return }
        sendToEngine()
        seek(patternMode ? 0 : clip?.start ?? 0)
    }

    // Where in the open pattern the song is, if it is there.
    var patternBeat: Double? {
        guard let pattern, let clip else { return nil }
        let p = engine.position
        if patternMode { return p }
        guard p >= clip.start, p < clip.end else { return nil }
        return (p - clip.start + clip.offset).truncatingRemainder(dividingBy: pattern.length)
    }

    // --- recording ---
    func record() {
        guard !recording else { stop(); return }
        guard let track else { message = "Select a track to record on."; return }
        if track.kind == .audio {
            if patternMode { patternMode = false }
            Microphone.allowed { [weak self] yes in
                guard let self else { return }
                if yes { self.startRecording(audio: true) }
                else { self.message = "To record, allow Jamar to use the microphone in the Settings app." }
            }
        } else {
            showsKeys = true
            startRecording(audio: false)
        }
    }
    private func startRecording(audio: Bool) {
        if playing { stop() }
        begin()
        take = Take()
        recording = true
        if audio {
            host.useMicrophone(true)
            do { try microphone.start(in: store.audio(songID)) } catch {
                recording = false
                before = nil
                host.useMicrophone(false)
                message = "Recording did not start. \(error.localizedDescription)"
                return
            }
        }
        engine.setMetronome(metronome || countIn)
        play()
        if !playing { finishRecording(at: 0) }
    }
    private func finishRecording(at end: Double) {
        if track?.kind == .audio { keepAudio(from: playedFrom) } else { for key in Array(take.held.keys) { recordOff(key, at: end) } }
        recording = false
        engine.setMetronome(metronome)
        self.end()
        engineBehind = true
    }

    // --- playing by hand ---
    @ObservationIgnored private var previewTrack = Engine.previewTrack
    func keyDown(_ key: Int, _ velocity: Int) {
        guard let t = trackIndex, project.tracks[t].kind != .audio else { return }
        engine.noteOn(key, velocity: velocity, track: t)
        if recording { recordOn(key, velocity) }
    }
    func keyUp(_ key: Int) {
        guard let t = trackIndex else { return }
        engine.noteOff(key, track: t)
        if recording { recordOff(key, at: heardBeat) }
    }
    // A short note, to hear what is being drawn.
    func preview(_ keys: [Int], velocity: Int = 100, seconds: Double = 0.25) {
        guard let t = trackIndex else { return }
        stopPreviews()
        previewTrack = t
        for key in keys { engine.noteOn(key, velocity: velocity, track: t); previews.append((key, Date().addingTimeInterval(seconds))) }
    }
    // Tries out an instrument without changing the track.
    func audition(_ ref: InstrumentRef) {
        host.start()
        stopPreviews()
        previewTrack = Engine.previewTrack
        engine.setInstrument(ref, on: previewTrack, sounds: live)
        let drums = ref.bank >= 120
        let kick = sounds.catalog.sounds.contains { $0.name == ref.name && $0.category == "Kicks" }
        for key in drums ? [36, 42] : kick ? [55] : [60, 64, 67] { engine.noteOn(key, velocity: 100, track: previewTrack); previews.append((key, Date().addingTimeInterval(0.7))) }
    }
    private func stopPreviews() {
        for p in previews { engine.noteOff(p.key, track: previewTrack) }
        previews = []
    }
}
