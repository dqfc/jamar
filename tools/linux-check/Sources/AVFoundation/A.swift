@_exported import Foundation
public typealias AVAudioFramePosition = Int64
public typealias AVAudioFrameCount = UInt32
public typealias OSStatus = Int32
public let noErr: OSStatus = 0
public let AVFormatIDKey = "a", AVSampleRateKey = "b", AVNumberOfChannelsKey = "c", AVEncoderBitRateKey = "d"
public let kAudioFormatMPEG4AAC: UInt32 = 1
public let AVAudioSessionInterruptionTypeKey = "i", AVAudioSessionRouteChangeReasonKey = "r"
public class AVAudioFormat { public init?(standardFormatWithSampleRate: Double, channels: UInt32) {}; public var sampleRate = 44100.0; public var channelCount: UInt32 = 2 }
public class AVAudioNode {}
public class AVAudioMixerNode: AVAudioNode {}
public struct AudioBufferList {}
public struct AudioTimeStamp {}
public struct AudioBuffer { public var mNumberChannels: UInt32 = 0, mDataByteSize: UInt32 = 0; public var mData: UnsafeMutableRawPointer? }
public struct UnsafeMutableAudioBufferListPointer { public init(_ p: UnsafeMutablePointer<AudioBufferList>) {}; public var count: Int { 0 }; public subscript(i: Int) -> AudioBuffer { AudioBuffer() } }
public typealias AVAudioSourceNodeRenderBlock = (UnsafeMutablePointer<Bool>, UnsafePointer<AudioTimeStamp>, AVAudioFrameCount, UnsafeMutablePointer<AudioBufferList>) -> OSStatus
public class AVAudioSourceNode: AVAudioNode { public init(format: AVAudioFormat, renderBlock: @escaping AVAudioSourceNodeRenderBlock) {} }
public class AVAudioEngine {
    public init() {}
    public func attach(_ n: AVAudioNode) {}
    public func connect(_ a: AVAudioNode, to: AVAudioNode, format: AVAudioFormat?) {}
    public let mainMixerNode = AVAudioMixerNode()
    public var isRunning: Bool { true }
    public func start() throws {}
    public func pause() {}
    public func stop() {}
}
extension Notification.Name { public static let AVAudioEngineConfigurationChange = Notification.Name("x") }
public class AVAudioSession {
    public static func sharedInstance() -> AVAudioSession { AVAudioSession() }
    public static let interruptionNotification = Notification.Name("1"), routeChangeNotification = Notification.Name("2"), mediaServicesWereResetNotification = Notification.Name("3")
    public enum InterruptionType: UInt { case ended = 0, began = 1 }
    public enum RouteChangeReason: UInt { case unknown = 0, oldDeviceUnavailable = 2 }
    public struct Category { public static let playback = Category(), playAndRecord = Category() }
    public struct Mode { public static let `default` = Mode() }
    public struct CategoryOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
        public static let defaultToSpeaker = Self(rawValue: 1), allowBluetoothA2DP = Self(rawValue: 2) }
    public func setCategory(_ c: Category, mode: Mode, options: CategoryOptions = []) throws {}
    public func setPreferredIOBufferDuration(_ d: TimeInterval) throws {}
    public func setActive(_ a: Bool) throws {}
    public var outputLatency: TimeInterval { 0 }
    public var inputLatency: TimeInterval { 0 }
    public var ioBufferDuration: TimeInterval { 0 }
}
public class AVAudioApplication { public class func requestRecordPermission(completionHandler: @escaping @Sendable (Bool) -> Void) {} }
public class AVAudioRecorder { public init(url: URL, settings: [String: Any]) throws { self.url = url }; public func record() -> Bool { true }; public func stop() {}; public var url: URL }
public class AVAudioPCMBuffer { public init?(pcmFormat: AVAudioFormat, frameCapacity: AVAudioFrameCount) {}
    public var floatChannelData: UnsafePointer<UnsafeMutablePointer<Float>>? { nil }; public var frameLength: AVAudioFrameCount = 0 }
public class AVAudioFile { public init(forReading: URL) throws { throw CocoaError(.fileReadCorruptFile) }; public var processingFormat: AVAudioFormat { fatalError() }; public var length: AVAudioFramePosition { 0 }
    public func read(into: AVAudioPCMBuffer, frameCount: AVAudioFrameCount) throws {} }
