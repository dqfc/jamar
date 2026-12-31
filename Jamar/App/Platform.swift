// The few places that need Objective-C selectors or text drawing. tools/linux-check
// has its own version of this file, so the rest can be checked without a Mac.
import UIKit

private final class Target: NSObject {
    static var key = 0
    let action: (UIGestureRecognizer) -> Void
    init(_ action: @escaping (UIGestureRecognizer) -> Void) { self.action = action }
    @objc func fire(_ g: UIGestureRecognizer) { action(g) }
}

extension UIView {
    @discardableResult
    func onGesture<G: UIGestureRecognizer>(_ gesture: G, _ action: @escaping (G) -> Void) -> G {
        let target = Target { if let g = $0 as? G { action(g) } }
        gesture.addTarget(target, action: #selector(Target.fire(_:)))
        objc_setAssociatedObject(gesture, &Target.key, target, .OBJC_ASSOCIATION_RETAIN)
        addGestureRecognizer(gesture)
        return gesture
    }
}

// Calls back once per frame until it is stopped.
final class FrameClock: NSObject {
    private var link: CADisplayLink?
    private let action: (Double) -> Void
    init(fps: Float = 60, _ action: @escaping (Double) -> Void) {
        self.action = action
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(fire(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, fps), maximum: max(60, fps), preferred: fps)
        link.add(to: .main, forMode: .common)
        self.link = link
    }
    @objc private func fire(_ link: CADisplayLink) { action(link.targetTimestamp - link.timestamp) }
    func stop() { link?.invalidate(); link = nil }
}

func drawText(_ text: String, at point: CGPoint, size: CGFloat, color: UIColor, bold: Bool = false) {
    text.draw(at: point, withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .medium), .foregroundColor: color])
}

func tick(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) { UIImpactFeedbackGenerator(style: style).impactOccurred() }
