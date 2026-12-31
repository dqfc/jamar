// The engine for Swift. One of these plays the song live, others make exports.
import CEngine
import Foundation

// Where the engine gets fonts and recordings from.
public protocol SoundSource: AnyObject {
    func font(named name: String) -> SoundFont?
    func audio(named file: String) -> AudioSample?
}

public final class Engine: @unchecked Sendable {
    public static let previewTrack = Project.maxTracks
    public let sampleRate: Double
    public let handle: OpaquePointer             // for the audio thread: je_render(handle, ...)

    private var instruments: [Int: InstrumentRef?] = [:]
    private var effects: [Int: Effects] = [:]
    private var flat: [JNote] = []
    private var flatSource: Project?

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        handle = je_create(sampleRate, Int32(Project.maxTracks + 1))
        je_set_mix(handle, Int32(Self.previewTrack), JMix(volume: 0.8, pan: 0, mute: false))
    }
    // The audio thread must be done with it.
    deinit { je_destroy(handle) }

    // Brings the engine up to date with the project. Only what has changed is sent.
    public func update(_ project: Project, sounds: SoundSource, playToEnd: Bool = true) {
        for i in 0..<Project.maxTracks {
            let track = i < project.tracks.count ? project.tracks[i] : nil
            setInstrument(track?.instrument, on: i, sounds: sounds)
            let heard = track.map(project.isHeard) ?? false
            je_set_mix(handle, Int32(i), JMix(volume: Float(track?.volume ?? 0), pan: Float(track?.pan ?? 0), mute: !heard))
            setEffects(track?.effects ?? Effects(), on: i)
        }
        je_set_master(handle, Float(project.masterVolume))
        je_set_loop(handle, project.loopOn, project.loopStart, project.loopEnd)

        // Faders move often, notes seldom.
        let same = flatSource.map { $0.patterns == project.patterns && $0.swing == project.swing && $0.tempo == project.tempo
            && $0.beatsPerBar == project.beatsPerBar && $0.tracks.map(\.clips) == project.tracks.map(\.clips) } ?? false
        guard !same else { return }
        flatSource = project
        flat = project.flatNotes().map {
            JNote(start: $0.start, length: $0.length, track: Int32($0.track), key: Int16($0.key), velocity: Int16($0.velocity))
        }
        var clips: [JClip] = [], keep: [AudioSample] = []
        for (i, track) in project.tracks.enumerated() {
            for clip in track.clips {
                guard let ref = clip.audio, let sample = sounds.audio(named: ref.file) else { continue }
                keep.append(sample)
                clips.append(JClip(start: clip.start, length: clip.length, offset: clip.offset * 60 / project.tempo,
                                   track: Int32(i), gain: Float(clip.gain), audio: sample.handle))
            }
        }
        withExtendedLifetime(keep) {
            flat.withUnsafeBufferPointer { notes in
                clips.withUnsafeBufferPointer { clips in
                    var song = JSong(notes: notes.baseAddress, noteCount: Int32(notes.count), clips: clips.baseAddress, clipCount: Int32(clips.count),
                                     tempo: project.tempo, beatsPerBar: Int32(project.beatsPerBar), end: playToEnd ? project.bars(project.end) : 0)
                    je_set_song(handle, &song)
                }
            }
        }
        je_collect(handle)
    }

    public func setInstrument(_ ref: InstrumentRef?, on track: Int, sounds: SoundSource) {
        if let now = instruments[track], now == ref { return }
        instruments[track] = .some(ref)
        guard let ref, let font = sounds.font(named: ref.font) else {
            je_set_instrument(handle, Int32(track), nil, 0)
            return
        }
        je_set_instrument(handle, Int32(track), font.handle, Int32(font.index(bank: ref.bank, preset: ref.preset)))
    }

    // After a SoundFont has been added or removed.
    public func forgetInstruments() { instruments = [:] }

    public func setEffects(_ e: Effects, on track: Int) {
        guard effects[track] != e else { return }
        effects[track] = e
        func n(_ v: Double) -> Float { Float(v) }
        func b(_ v: Bool) -> Float { v ? 1 : 0 }
        var fx = JEffects(
            eqOn: b(e.eq.on), eqLow: n(e.eq.low), eqMid: n(e.eq.mid), eqHigh: n(e.eq.high),
            filterOn: b(e.filter.on), filterMode: Float(e.filter.mode.rawValue), filterCutoff: n(e.filter.cutoff), filterResonance: n(e.filter.resonance),
            driveOn: b(e.drive.on), driveAmount: n(e.drive.amount), driveTone: n(e.drive.tone), driveMix: n(e.drive.mix),
            compOn: b(e.comp.on), compThreshold: n(e.comp.threshold), compRatio: n(e.comp.ratio), compGain: n(e.comp.gain),
            chorusOn: b(e.chorus.on), chorusRate: n(e.chorus.rate), chorusDepth: n(e.chorus.depth), chorusMix: n(e.chorus.mix),
            delayOn: b(e.delay.on), delayBeats: n(e.delay.beats), delayFeedback: n(e.delay.feedback), delayMix: n(e.delay.mix),
            reverbOn: b(e.reverb.on), reverbSize: n(e.reverb.size), reverbDamp: n(e.reverb.damp), reverbMix: n(e.reverb.mix))
        je_set_effects(handle, Int32(track), &fx)
    }

    public func play(from beat: Double, countIn: Double = 0) { je_play(handle, beat, countIn) }
    public func stop() { je_stop(handle) }
    public func seek(to beat: Double) { je_seek(handle, beat) }
    public var isPlaying: Bool { je_is_playing(handle) }
    public var position: Double { je_position(handle) }
    public func setMetronome(_ on: Bool) { je_set_metronome(handle, on) }
    public func noteOn(_ key: Int, velocity: Int = 100, track: Int) { je_note_on(handle, Int32(track), Int32(key), Int32(velocity)) }
    public func noteOff(_ key: Int, track: Int) { je_note_off(handle, Int32(track), Int32(key)) }
    public func allNotesOff() { je_all_notes_off(handle) }
    public func bend(_ semitones: Double, track: Int) { je_bend(handle, Int32(track), Float(semitones)) }
    public var voices: Int { Int(je_voice_count(handle)) }
    // The peaks since the last call; no track means the whole mix.
    public func meter(_ track: Int? = nil) -> (left: Float, right: Float) {
        var l: Float = 0, r: Float = 0
        je_meter(handle, Int32(track ?? -1), &l, &r)
        return (l, r)
    }
    public func collect() { je_collect(handle) }

    public func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        je_render(handle, left, right, Int32(frames))
    }
}
