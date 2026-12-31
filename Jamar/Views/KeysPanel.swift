// The keyboard and the drum pads, for playing and recording with several fingers.
import SwiftUI
import UIKit
import JamarCore

final class KeysView: UIView {
    var pads: [Int]? { didSet { if pads != oldValue { release(); setNeedsDisplay() } } }
    var lowest = 48 { didSet { if lowest != oldValue { release(); setNeedsDisplay() } } }
    var scale = Scale() { didSet { if scale != oldValue { setNeedsDisplay() } } }
    var color = Theme.accent { didSet { if color != oldValue { setNeedsDisplay() } } }
    var down: (Int, Int) -> Void = { _, _ in }
    var up: (Int) -> Void = { _ in }
    private var fingers: [ObjectIdentifier: Int] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = true
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityLabel = "Keyboard"
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func willMove(toWindow window: UIWindow?) { super.willMove(toWindow: window); if window == nil { release() } }

    // --- places ---
    private var whites: Int { max(8, min(29, Int(bounds.width / (bounds.width > 700 ? 54 : 44)))) }
    private var whiteWidth: CGFloat { bounds.width / CGFloat(whites) }
    private static let steps = [0, 2, 4, 5, 7, 9, 11]
    private func white(_ i: Int) -> Int { lowest + i / 7 * 12 + Self.steps[i % 7] }
    private func rect(white i: Int) -> CGRect { CGRect(x: CGFloat(i) * whiteWidth, y: 0, width: whiteWidth, height: bounds.height) }
    private var blacks: [(key: Int, rect: CGRect)] {
        (0..<whites).compactMap { i in
            guard ![2, 6].contains(i % 7) else { return nil }
            let w = whiteWidth * 0.62
            return (white(i) + 1, CGRect(x: CGFloat(i + 1) * whiteWidth - w / 2, y: 0, width: w, height: bounds.height * 0.6))
        }
    }
    private var columns: Int { max(3, min(pads?.count ?? 1, Int((CGFloat(pads?.count ?? 1) / max(1, (bounds.height / 74).rounded(.down))).rounded(.up)))) }
    private func rect(pad i: Int) -> CGRect {
        let count = pads?.count ?? 1, rows = Int((Double(count) / Double(columns)).rounded(.up))
        let w = bounds.width / CGFloat(columns), h = bounds.height / CGFloat(rows)
        return CGRect(x: CGFloat(i % columns) * w, y: bounds.height - CGFloat(i / columns + 1) * h, width: w, height: h).insetBy(dx: 3, dy: 3)
    }
    // Lower on the key is louder.
    private func hit(_ p: CGPoint) -> (key: Int, velocity: Int)? {
        guard bounds.contains(p) else { return nil }
        func loud(_ r: CGRect) -> Int { Int(64 + 63 * min(1, max(0, (p.y - r.minY) / (r.height * 0.85)))) }
        if let pads {
            guard let i = pads.indices.first(where: { rect(pad: $0).insetBy(dx: -3, dy: -3).contains(p) }) else { return nil }
            return (pads[i], loud(rect(pad: i)))
        }
        if let b = blacks.first(where: { $0.rect.contains(p) }) { return b.key <= 127 ? (b.key, loud(b.rect)) : nil }
        let i = min(whites - 1, max(0, Int(p.x / whiteWidth)))
        return white(i) <= 127 ? (white(i), loud(rect(white: i))) : nil
    }

    // --- fingers ---
    private func set(_ touch: UITouch, _ to: (key: Int, velocity: Int)?) {
        let id = ObjectIdentifier(touch), old = fingers[id]
        guard old != to?.key else { return }
        fingers[id] = to?.key
        if let old, !fingers.values.contains(old) { up(old) }
        if let to { down(to.key, to.velocity) }
        setNeedsDisplay()
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { set(t, hit(t.location(in: self))) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if pads == nil { for t in touches { set(t, hit(t.location(in: self))) } }           // sliding over the keys plays them
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { set(t, nil) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { set(t, nil) } }
    private func release() { let keys = Set(fingers.values); fingers = [:]; for k in keys { up(k) } }

    // --- drawing ---
    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let held = Set(fingers.values)
        c.setFillColor(UIColor(hex: Theme.line).cgColor); c.fill(bounds)
        func box(_ r: CGRect, _ radius: CGFloat, _ color: UIColor) { c.setFillColor(color.cgColor); c.addPath(UIBezierPath(roundedRect: r, cornerRadius: radius).cgPath); c.fillPath() }
        if let pads {
            for (i, key) in pads.enumerated() {
                let r = self.rect(pad: i), on = held.contains(key)
                box(r, 8, on ? UIColor.shade(color, 0.35) : UIColor(hex: Theme.raised))
                box(CGRect(x: r.minX + 8, y: r.minY + 7, width: min(26, r.width - 16), height: 4), 2, on ? .white : UIColor(hex: color))
                c.saveGState(); c.clip(to: r)
                drawText(Drums.name(key), at: CGPoint(x: r.minX + 8, y: r.maxY - 22), size: 12, color: UIColor(hex: on ? Theme.line : Theme.text), bold: true)
                c.restoreGState()
            }
            return
        }
        for i in 0..<whites {
            let key = white(i), r = self.rect(white: i).insetBy(dx: 1, dy: 0)
            guard key <= 127 else { continue }
            let on = held.contains(key)
            box(CGRect(x: r.minX, y: -8, width: r.width, height: r.height + 6), 5, on ? UIColor.shade(color, 0.2) : UIColor(hex: 0xE4E8EB))
            if key % 12 == 0 { drawText(noteName(key), at: CGPoint(x: r.midX - 8, y: r.maxY - 22), size: 12, color: UIColor(hex: 0x4A535C), bold: true) }
            mark(c, key, CGPoint(x: r.midX, y: r.maxY - 32))
        }
        for b in blacks where b.key <= 127 {
            box(CGRect(x: b.rect.minX, y: -6, width: b.rect.width, height: b.rect.height + 6), 4, UIColor(hex: 0x14181B))
            box(CGRect(x: b.rect.minX + 2, y: -6, width: b.rect.width - 4, height: b.rect.height + 1), 3, held.contains(b.key) ? UIColor.shade(color, -0.1) : UIColor(hex: 0x363E45))
            mark(c, b.key, CGPoint(x: b.rect.midX, y: b.rect.maxY - 14))
        }
    }
    // A dot on the keys of the song's scale.
    private func mark(_ c: CGContext, _ key: Int, _ p: CGPoint) {
        guard scale.name != "None", scale.contains(key) else { return }
        c.setFillColor(UIColor(hex: Theme.accent).cgColor)
        c.fillEllipse(in: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
    }
}

struct KeysPanel: View {
    @Environment(Studio.self) private var studio
    @State private var padsWanted = true
    var body: some View {
        @Bindable var studio = studio
        let drums = studio.track?.kind == .drums
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if drums {
                    Button { padsWanted.toggle() } label: { ChipFace(icon: padsWanted ? "circle.grid.3x3.fill" : "pianokeys", text: padsWanted ? "Pads" : "Keys") }.buttonStyle(PressStyle())
                }
                if !drums || !padsWanted {
                    IconButton("chevron.left", "One octave down", size: 36) { studio.octave = max(0, studio.octave - 1) }.disabled(studio.octave <= 0)
                    Text("C\(studio.octave)").font(.system(size: 13, weight: .bold)).monospacedDigit().frame(width: 30)
                    IconButton("chevron.right", "One octave up", size: 36) { studio.octave = min(8, studio.octave + 1) }.disabled(studio.octave >= 8)
                }
                Text(studio.track?.name ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: Theme.track(studio.track?.color ?? 0))).lineLimit(1).padding(.leading, 4)
                Spacer(minLength: 0)
                Button { studio.recordSnap.toggle() } label: { ChipFace(icon: "record.circle", text: studio.recordSnap ? "Snap on" : "Snap off", on: studio.recordSnap) }
                    .buttonStyle(PressStyle()).accessibilityLabel("Snap recorded notes to the grid")
                IconButton("chevron.down", "Hide the keyboard", size: 36) { studio.showsKeys = false }
            }
            .foregroundStyle(Color(hex: Theme.text))
            .padding(.horizontal, 8).padding(.vertical, 4)
            Host(studio: studio, pads: drums && padsWanted ? Array(Drums.rows.map(\.key).prefix(16)) : nil, lowest: (studio.octave + 1) * 12,
                 scale: studio.project.scale, color: Theme.track(studio.track?.color ?? 0))
        }
        .background(Color(hex: Theme.window))
    }
    struct Host: UIViewRepresentable {
        let studio: Studio, pads: [Int]?, lowest: Int, scale: Scale, color: Int
        func makeUIView(context: Context) -> KeysView {
            let view = KeysView(frame: .zero)
            view.down = { [studio] key, velocity in studio.keyDown(key, velocity) }
            view.up = { [studio] key in studio.keyUp(key) }
            return view
        }
        func updateUIView(_ view: KeysView, context: Context) { view.pads = pads; view.lowest = lowest; view.scale = scale; view.color = color }
    }
}
