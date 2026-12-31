// In place of Jamar/App/Platform.swift.
import UIKit

extension UIView {
    @discardableResult func onGesture<G: UIGestureRecognizer>(_ gesture: G, _ action: @escaping @MainActor (G) -> Void) -> G { addGestureRecognizer(gesture); return gesture }
}
final class FrameClock { init(fps: Float = 60, _ action: @escaping @MainActor (Double) -> Void) {}; func stop() {} }
func drawText(_ text: String, at p: CGPoint, size: CGFloat, color: UIColor, bold: Bool = false) { currentContext?.text(text, p, size, color.cgColor, bold) }
@MainActor func tick(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {}
@MainActor func pickFiles(many: Bool, _ use: @escaping @MainActor ([URL]) -> Void) {}

extension URL {
    static var documentsDirectory: URL { folder("Documents") }
    static var applicationSupportDirectory: URL { folder("Support") }
    private static func folder(_ name: String) -> URL {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["JAMAR_HOME"] ?? "/tmp/jamar-check").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
}
