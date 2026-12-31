// Stand-ins for the parts of UIKit, Core Graphics and Core Animation that the app
// uses. The drawing context writes SVG.
@_exported import Foundation

// --- Core Graphics ---
extension CGRect {
    public func inset(by i: UIEdgeInsets) -> CGRect { CGRect(x: minX + i.left, y: minY + i.top, width: width - i.left - i.right, height: height - i.top - i.bottom) }
}
public struct CGColor: Equatable { var css: String, alpha: CGFloat }
public struct CGPath { var d: String }
public final class CGContext {
    public private(set) var svg = ""
    private var fillStyle = "", strokeStyle = "", lineWidth: CGFloat = 1, path = "", groups = [0], clips = 0
    private static var number = 0
    public init() {}
    private func n(_ v: CGFloat) -> String { String((Double(v) * 100).rounded() / 100) }
    func box(_ r: CGRect) -> String { "M\(n(r.minX)) \(n(r.minY))h\(n(r.width))v\(n(r.height))h\(n(-r.width))z" }
    public func setFillColor(_ c: CGColor) { fillStyle = "fill=\"\(c.css)\" fill-opacity=\"\(n(c.alpha))\"" }
    public func setStrokeColor(_ c: CGColor) { strokeStyle = "fill=\"none\" stroke=\"\(c.css)\" stroke-opacity=\"\(n(c.alpha))\"" }
    public func setLineWidth(_ w: CGFloat) { lineWidth = w }
    public func fill(_ r: CGRect) { precondition(r.minX.isFinite && r.width.isFinite && r.minY.isFinite && r.height.isFinite); svg += "<path \(fillStyle) d=\"\(box(r))\"/>\n" }
    public func fillEllipse(in r: CGRect) { svg += "<ellipse \(fillStyle) cx=\"\(n(r.midX))\" cy=\"\(n(r.midY))\" rx=\"\(n(r.width / 2))\" ry=\"\(n(r.height / 2))\"/>\n" }
    public func stroke(_ r: CGRect) { svg += "<path \(strokeStyle) stroke-width=\"\(n(lineWidth))\" d=\"\(box(r))\"/>\n" }
    public func move(to p: CGPoint) { path += "M\(n(p.x)) \(n(p.y))" }
    public func addLine(to p: CGPoint) { path += "L\(n(p.x)) \(n(p.y))" }
    public func addPath(_ p: CGPath) { path += p.d }
    public func fillPath() { svg += "<path \(fillStyle) d=\"\(path)\"/>\n"; path = "" }
    public func strokePath() { svg += "<path \(strokeStyle) stroke-width=\"\(n(lineWidth))\" d=\"\(path)\"/>\n"; path = "" }
    public func saveGState() { groups.append(0) }
    public func restoreGState() { svg += String(repeating: "</g>\n", count: groups.removeLast()) }
    private func clip(_ d: String) { Self.number += 1; svg += "<clipPath id=\"c\(Self.number)\"><path d=\"\(d)\"/></clipPath><g clip-path=\"url(#c\(Self.number))\">\n"; groups[groups.count - 1] += 1 }
    public func clip(to r: CGRect) { clip(box(r)) }
    public func clip() { clip(path); path = "" }
    public func text(_ s: String, _ p: CGPoint, _ size: CGFloat, _ c: CGColor, _ bold: Bool) {
        svg += "<text x=\"\(n(p.x))\" y=\"\(n(p.y + size * 0.95))\" font-family=\"Inter, Helvetica, Arial\" font-weight=\"\(bold ? 600 : 500)\" font-size=\"\(n(size))\" fill=\"\(c.css)\">\(s.replacingOccurrences(of: "&", with: "&amp;"))</text>\n"
    }
}
nonisolated(unsafe) public var currentContext: CGContext?
public func UIGraphicsGetCurrentContext() -> CGContext? { currentContext }

public class UIColor: NSObject {
    public let cgColor: CGColor
    public required init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        func h(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        cgColor = CGColor(css: "rgb(\(h(red)),\(h(green)),\(h(blue)))", alpha: alpha)
    }
    public static let white = UIColor(red: 1, green: 1, blue: 1, alpha: 1)
}
public class UIBezierPath {
    public let cgPath: CGPath
    public init(roundedRect r: CGRect, cornerRadius: CGFloat) {
        let k = max(0, min(cornerRadius, r.width / 2, r.height / 2)), w = r.width - 2 * k, h = r.height - 2 * k
        cgPath = CGPath(d: "M\(r.minX + k) \(r.minY)h\(w)a\(k) \(k) 0 0 1 \(k) \(k)v\(h)a\(k) \(k) 0 0 1 \(-k) \(k)h\(-w)a\(k) \(k) 0 0 1 \(-k) \(-k)v\(-h)a\(k) \(k) 0 0 1 \(k) \(-k)z")
    }
}

// --- Core Animation ---
open class CALayer { public init() {}; public var backgroundColor: CGColor?, isHidden = false, cornerRadius: CGFloat = 0, frame = CGRect.zero; public func addSublayer(_ l: CALayer) {} }
public class CATransaction { public class func begin() {}; public class func commit() {}; public class func setDisableActions(_ b: Bool) {} }

// --- UIKit ---
public struct UIEdgeInsets: Equatable { public var top, left, bottom, right: CGFloat; public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) { self.top = top; self.left = left; self.bottom = bottom; self.right = right } }
public struct UIAccessibilityTraits: OptionSet, Sendable { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }; public static let allowsDirectInteraction = Self(rawValue: 1) }
@MainActor open class UIResponder: NSObject {
    open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {}
    open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}
}
public class UIEvent: NSObject {}
@MainActor public class UITouch: NSObject { public func location(in v: UIView?) -> CGPoint { .zero } }
public class UIWindow: NSObject {}
@MainActor open class UIView: UIResponder {
    public enum ContentMode { case redraw }
    public init(frame: CGRect) { bounds = CGRect(origin: .zero, size: frame.size); super.init() }
    public required init?(coder: NSCoder) { nil }
    public var bounds: CGRect, isOpaque = true, contentMode = ContentMode.redraw, clipsToBounds = false, isMultipleTouchEnabled = false
    public var window: UIWindow? { nil }
    public let layer = CALayer()
    public var isAccessibilityElement = false, accessibilityTraits: UIAccessibilityTraits = [], accessibilityLabel: String?
    open func setNeedsDisplay() {}
    open func layoutSubviews() {}
    open func draw(_ rect: CGRect) {}
    open func didMoveToWindow() {}
    open func willMove(toWindow: UIWindow?) {}
    open func addGestureRecognizer(_ g: UIGestureRecognizer) {}
}
@MainActor public protocol UIGestureRecognizerDelegate: NSObjectProtocol {
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool
}
@MainActor open class UIGestureRecognizer: NSObject {
    public enum State { case possible, began, changed, ended, cancelled, failed }
    public override init() {}
    public var state = State.possible
    public weak var delegate: UIGestureRecognizerDelegate?
    public var numberOfTouches: Int { 0 }
    public func location(in v: UIView?) -> CGPoint { .zero }
    public func location(ofTouch: Int, in v: UIView?) -> CGPoint { .zero }
}
public struct UIScrollTypeMask: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let all = Self(rawValue: 3) }
public class UIPanGestureRecognizer: UIGestureRecognizer {
    public var maximumNumberOfTouches = 9, minimumNumberOfTouches = 1, allowedScrollTypesMask: UIScrollTypeMask = []
    public func translation(in v: UIView?) -> CGPoint { .zero }
    public func setTranslation(_ p: CGPoint, in v: UIView?) {}
    public func velocity(in v: UIView?) -> CGPoint { .zero }
}
public class UIPinchGestureRecognizer: UIGestureRecognizer { public var scale: CGFloat = 1 }
public class UITapGestureRecognizer: UIGestureRecognizer {}
public class UILongPressGestureRecognizer: UIGestureRecognizer { public var minimumPressDuration = 0.5 }
@MainActor public class UIImpactFeedbackGenerator { public enum FeedbackStyle { case light, medium }; public init(style: FeedbackStyle) {}; public func impactOccurred() {} }
