// Recording what is played on the keys, and what the microphone hears.
import AVFoundation
import JamarCore

struct Take {
    var held: [Int: (beat: Double, velocity: Int)] = [:]
    var clips: Set<UUID> = []                    // made by this recording, so they may grow
}

extension Studio {
    // What the player hears right now is a little older than what the engine makes.
    var heardBeat: Double { engine.position - host.outputDelay * project.tempo / 60 }

    func recordOn(_ key: Int, _ velocity: Int) { take.held[key] = (heardBeat, velocity) }

    func recordOff(_ key: Int, at end: Double) {
        guard let held = take.held.removeValue(forKey: key), let t = trackIndex else { return }
        let grid = recordSnap ? max(snap, 0.0625) : 0
        let start = max(0, NoteTools.snap(held.beat, grid))
        // When the loop has started over in between, the note lasts until its end.
        let limit = patternMode ? pattern?.length ?? 4 : project.loopOn ? project.loopEnd : .infinity
        let length = max(0.1, end >= held.beat ? end - held.beat : limit - held.beat)
        let note = Note(start: 0, length: length, key: key, velocity: held.velocity)
        live { p in
            if patternMode {
                guard let i = p.patterns.firstIndex(where: { $0.id == clip?.pattern }) else { return }
                var note = note
                note.start = start.truncatingRemainder(dividingBy: p.patterns[i].length)
                p.patterns[i].notes.append(note)
                return
            }
            let bar = Double(p.beatsPerBar)
            var c = p.tracks[t].clips.firstIndex { $0.start <= start && start < $0.end && $0.pattern != nil }
            if c == nil {
                let first = (start / bar).rounded(.down) * bar
                let next = p.tracks[t].clips.map(\.start).filter { $0 > start }.min() ?? .infinity
                if let grow = p.tracks[t].clips.firstIndex(where: { take.clips.contains($0.id) && $0.end <= start && next > start }),
                   !p.tracks[t].clips.contains(where: { $0.start >= p.tracks[t].clips[grow].end && $0.start < start }),
                   let i = p.patterns.firstIndex(where: { $0.id == p.tracks[t].clips[grow].pattern }) {
                    let length = min(first + bar, next) - p.tracks[t].clips[grow].start
                    p.tracks[t].clips[grow].length = length
                    p.patterns[i].length = length
                    c = grow
                } else {
                    let begin = max(first, p.tracks[t].clips.map(\.end).filter { $0 <= start }.max() ?? 0)
                    let fresh = Pattern(name: p.newPatternName(p.tracks[t].name), length: min(first + bar, next) - begin)
                    let clip = Clip(start: begin, length: fresh.length, pattern: fresh.id)
                    p.patterns.append(fresh)
                    p.tracks[t].clips.append(clip)
                    take.clips.insert(clip.id)
                    c = p.tracks[t].clips.count - 1
                }
            }
            guard let c, let i = p.patterns.firstIndex(where: { $0.id == p.tracks[t].clips[c].pattern }) else { return }
            var note = note
            note.start = (start - p.tracks[t].clips[c].start + p.tracks[t].clips[c].offset).truncatingRemainder(dividingBy: p.patterns[i].length)
            p.patterns[i].notes.append(note)
        }
        if clip == nil, let made = take.clips.first, let track = trackID { select(clip: made, on: track) }
    }

    func keepAudio(from start: Double) {
        let file = microphone.stop()
        let beat = 60 / project.tempo
        let early = (countIn ? Double(project.beatsPerBar) : 0) + (host.outputDelay + host.inputDelay) / beat
        host.useMicrophone(false)
        guard let file, let t = trackIndex, let sample = sounds.audio(named: file) else { message = "Nothing was recorded."; return }
        let length = sample.seconds / beat - early
        guard length > 0.1 else { return }
        live { p in
            let number = p.tracks[t].clips.count + 1
            var clip = Clip(start: start, length: length, audio: AudioRef(file: file, name: "Take \(number)", seconds: sample.seconds))
            clip.offset = early
            p.tracks[t].clips.append(clip)
        }
        recordingsChanged += 1
    }

    // A sound file becomes a clip on an audio track.
    func addRecording(from url: URL, name: String) throws {
        let file = UUID().uuidString + "." + url.pathExtension.lowercased(), target = store.audio(songID).appending(path: file)
        try FileManager.default.copyItem(at: url, to: target)
        guard let sample = sounds.audio(named: file) else {
            try? FileManager.default.removeItem(at: target)
            throw StudioError("“\(url.lastPathComponent)” is not a sound file that Jamar can read.")
        }
        let at = NoteTools.snapDown(patternMode ? 0 : max(0, levels.position), Double(project.beatsPerBar))
        var clip = Clip(start: at, length: sample.seconds * project.tempo / 60, audio: AudioRef(file: file, name: name, seconds: sample.seconds))
        clip.gain = 1
        if track?.kind != .audio { addTrack(.audio, name: name) }
        guard let t = trackIndex, project.tracks[t].kind == .audio else { return }
        edit { $0.tracks[t].clips.append(clip) }
        select(clip: clip.id, on: project.tracks[t].id)
        recordingsChanged += 1
    }
}

final class Microphone {
    private var recorder: AVAudioRecorder?

    static func allowed(_ then: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { yes in DispatchQueue.main.async { then(yes) } }
    }

    func start(in folder: URL) throws {
        let url = folder.appending(path: UUID().uuidString + ".m4a")
        let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44100.0, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 192_000]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        guard recorder.record() else { throw StudioError("The microphone is not available.") }
        self.recorder = recorder
    }

    // Returns the name of the file.
    func stop() -> String? {
        guard let recorder else { return nil }
        recorder.stop()
        self.recorder = nil
        return recorder.url.lastPathComponent
    }
}
