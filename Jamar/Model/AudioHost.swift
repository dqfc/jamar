// Connects the engine to the speaker, and keeps it connected when calls,
// headphones and other apps get in the way.
import AVFoundation
import JamarCore

final class AudioHost {
    let engine = Engine(sampleRate: 44100)
    var interrupted: () -> Void = {}             // playback should stop
    private(set) var failure: String?
    private var output = AVAudioEngine()
    private var recording = false
    private var observers: [NSObjectProtocol] = []

    init() {
        connect()
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ body: @escaping @Sendable (Notification) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main, using: body))
        }
        on(AVAudioSession.interruptionNotification) { [weak self] note in
            let kind = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            if kind == .began { self?.interrupted() } else { self?.start() }
        }
        on(AVAudioSession.routeChangeNotification) { [weak self] note in
            let why = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            if why == .oldDeviceUnavailable { self?.interrupted() }          // headphones were pulled out
        }
        on(.AVAudioEngineConfigurationChange) { [weak self] _ in self?.start() }
        on(AVAudioSession.mediaServicesWereResetNotification) { [weak self] _ in
            self?.interrupted()
            self?.connect()
            self?.start()
        }
    }

    private func connect() {
        output = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: engine.sampleRate, channels: 2)!
        let source = Self.source(engine, format)
        output.attach(source)
        output.connect(source, to: output.mainMixerNode, format: format)     // the mixer converts the rate if needed
    }

    // This block runs on the audio thread, so it must not touch anything but the engine.
    private static func source(_ engine: Engine, _ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, list -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count == 2, let l = buffers[0].mData, let r = buffers[1].mData else { return noErr }
            engine.render(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), Int(frames))
            return noErr
        }
    }

    func start() {
        let session = AVAudioSession.sharedInstance()
        do {
            if recording { try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP]) }
            else { try session.setCategory(.playback, mode: .default, options: []) }
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
            if !output.isRunning { try output.start() }
            failure = nil
        } catch { failure = error.localizedDescription }
    }

    func pause() { output.pause() }

    func useMicrophone(_ on: Bool) {
        guard on != recording else { return }
        recording = on
        output.stop()
        start()
    }

    // How long after the engine made a sound it is heard, in seconds.
    var outputDelay: Double { let s = AVAudioSession.sharedInstance(); return s.outputLatency + s.ioBufferDuration }
    var inputDelay: Double { AVAudioSession.sharedInstance().inputLatency }
}
