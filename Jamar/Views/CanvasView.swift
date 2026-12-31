// What the piano roll and the song view have in common: a time axis with a
// ruler, rows, scrolling with momentum, pinching to zoom, and the playhead.
import UIKit
import JamarCore

class CanvasView: UIView, UIGestureRecognizerDelegate {
    let studio: Studio
    var scroll = CGPoint.zero
    var beatWidth: CGFloat = 40
    var rowHeight: CGFloat = 20
    var inset = UIEdgeInsets(top: 26, left: 0, bottom: 0, right: 0)
    var beatWidths: ClosedRange<CGFloat> = 6...400
    var rowHeights: ClosedRange<CGFloat> = 12...60

    private let playhead = CALayer(), playheadTop = CALayer()
    private var clock: FrameClock?
    private var speed = CGPoint.zero             // momentum, in points per second
    private var taken = false                    // the drag belongs to the subclass and does not scroll
    private var following = true
    private var lastX: CGFloat = 0
    private var pinchWide = true

    init(studio: Studio) {
        self.studio = studio
        super.init(frame: .zero)
        isOpaque = true
        contentMode = .redraw
        clipsToBounds = true
        isMultipleTouchEnabled = true
        for l in [playhead, playheadTop] { l.backgroundColor = UIColor(hex: Theme.accent).cgColor; l.isHidden = true; layer.addSublayer(l) }
        playheadTop.cornerRadius = 3

        let one = onGesture(UIPanGestureRecognizer()) { [weak self] g in self?.panned(g) }
        one.maximumNumberOfTouches = 1
        let two = onGesture(UIPanGestureRecognizer()) { [weak self] g in self?.scrolled(g) }
        two.minimumNumberOfTouches = 2
        two.allowedScrollTypesMask = .all
        two.delegate = self
        onGesture(UIPinchGestureRecognizer()) { [weak self] g in self?.pinched(g) }.delegate = self
        onGesture(UITapGestureRecognizer()) { [weak self] g in
            guard let self else { return }
            self.speed = .zero
            self.tapped(at: g.location(in: self))
        }
        onGesture(UILongPressGestureRecognizer()) { [weak self] g in self?.pressed(g) }.minimumPressDuration = 0.35
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    // --- for the subclasses ---
    var content: CGSize { .zero }                // without the insets
    var playheadBeat: Double? { nil }
    func dragBegan(at p: CGPoint) -> Bool { false }        // true: takes the drag instead of scrolling
    func pressBegan(at p: CGPoint) -> Bool { false }       // the same after holding still
    func dragMoved(to p: CGPoint) {}
    func dragEnded() {}
    func tapped(at p: CGPoint) {}
    func didScroll() {}
    func paint(_ c: CGContext) {}

    // --- geometry ---
    var area: CGRect { bounds.inset(by: inset) }
    func x(_ beat: Double) -> CGFloat { inset.left + CGFloat(beat) * beatWidth - scroll.x }
    func beat(at x: CGFloat) -> Double { Double((x - inset.left + scroll.x) / beatWidth) }
    func y(row: Int) -> CGFloat { inset.top + CGFloat(row) * rowHeight - scroll.y }
    func row(at y: CGFloat) -> Int { Int(((y - inset.top + scroll.y) / rowHeight).rounded(.down)) }

    func clampScroll() {
        scroll.x = min(max(0, content.width - area.width), max(0, scroll.x))
        scroll.y = min(max(0, content.height - area.height), max(0, scroll.y))
    }
    private func moveScroll(_ dx: CGFloat, _ dy: CGFloat) {
        let old = scroll
        scroll.x -= dx; scroll.y -= dy
        clampScroll()
        if scroll != old { didScroll(); setNeedsDisplay() } else { speed = .zero }
    }
    override func layoutSubviews() { super.layoutSubviews(); clampScroll(); placePlayhead() }
    override func draw(_ rect: CGRect) { if let c = UIGraphicsGetCurrentContext() { paint(c) } }

    // --- gestures ---
    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        (a is UIPinchGestureRecognizer && b is UIPanGestureRecognizer) || (b is UIPinchGestureRecognizer && a is UIPanGestureRecognizer)
    }
    private func panned(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        if g.state == .began {
            let t = g.translation(in: self)
            speed = .zero
            let start = CGPoint(x: p.x - t.x, y: p.y - t.y)
            taken = dragBegan(at: start)
            if taken { dragMoved(to: start) }        // so that painting does not miss the first place
        }
        guard taken else { scrolled(g); return }
        switch g.state {
        case .began, .changed: dragMoved(to: p)
        default: dragEnded(); taken = false
        }
    }
    private func scrolled(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        moveScroll(t.x, t.y)
        following = false
        speed = .zero
        if g.state == .ended { speed = g.velocity(in: self) }
    }
    private func pressed(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            taken = pressBegan(at: p)
            if taken { tick(.medium) }
        case .changed: if taken { dragMoved(to: p) }
        default:
            if taken { dragEnded() }
            taken = false
        }
    }
    // Zooms sideways or up and down, depending on how the fingers lie.
    private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .began, g.numberOfTouches > 1 {
            let a = g.location(ofTouch: 0, in: self), b = g.location(ofTouch: 1, in: self)
            pinchWide = abs(a.x - b.x) >= abs(a.y - b.y)
        }
        guard g.state == .changed else { return }
        let p = g.location(in: self)
        zoom(by: g.scale, at: p, wide: pinchWide)
        g.scale = 1
    }
    func zoom(by scale: CGFloat, at p: CGPoint, wide: Bool) {
        if wide {
            let at = CGFloat(beat(at: p.x))
            beatWidth = min(beatWidths.upperBound, max(beatWidths.lowerBound, beatWidth * scale))
            scroll.x = at * beatWidth - (p.x - inset.left)
        } else {
            let at = (p.y - inset.top + scroll.y) / rowHeight
            rowHeight = min(rowHeights.upperBound, max(rowHeights.lowerBound, rowHeight * scale))
            scroll.y = at * rowHeight - (p.y - inset.top)
        }
        clampScroll()
        didScroll()
        setNeedsDisplay()
    }

    // --- every frame ---
    override func didMoveToWindow() {
        super.didMoveToWindow()
        clock?.stop()
        clock = window == nil ? nil : FrameClock { [weak self] time in self?.frame(time) }
    }
    private func frame(_ time: Double) {
        if abs(speed.x) > 8 || abs(speed.y) > 8 {
            let t = CGFloat(min(0.05, time)), v = speed
            moveScroll(v.x * t, v.y * t)
            if speed != .zero { let k = CGFloat(pow(0.045, Double(t))); speed = CGPoint(x: v.x * k, y: v.y * k) }
        }
        placePlayhead()
    }
    private func placePlayhead() {
        guard let beat = playheadBeat else { playhead.isHidden = true; playheadTop.isHidden = true; return }
        if !studio.playing { following = true }
        // Turns the page when the playhead leaves on the right, unless the user is looking elsewhere.
        if studio.playing, area.width > 0 {
            let place = x(beat)
            if place >= area.minX, place <= area.maxX { following = true }
            if following, place > area.maxX - 12 || place < area.minX {
                let old = scroll.x
                scroll.x = CGFloat(beat) * beatWidth - 12
                clampScroll()
                if old != scroll.x { didScroll(); setNeedsDisplay() }
            }
        }
        let at = x(beat)
        guard at != lastX || playhead.isHidden || playhead.frame.height != bounds.height - inset.top else { return }
        lastX = at
        let hidden = at < inset.left - 1 || at > bounds.maxX
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playhead.isHidden = hidden; playheadTop.isHidden = hidden
        playhead.frame = CGRect(x: at - 1, y: inset.top, width: 2, height: bounds.height - inset.top)
        playheadTop.frame = CGRect(x: at - 6, y: inset.top - 11, width: 12, height: 10)
        CATransaction.commit()
    }

    // --- shared drawing ---
    func fill(_ c: CGContext, _ r: CGRect, _ color: UIColor) { c.setFillColor(color.cgColor); c.fill(r) }

    // Lines for steps, beats and bars.
    func drawGrid(_ c: CGContext, in r: CGRect, step: Double, until end: Double) {
        let bar = studio.project.beatsPerBar
        var unit = step > 0 ? step : 0.25
        while CGFloat(unit) * beatWidth < 7 { unit *= 2 }
        var i = Int(max(0, (beat(at: r.minX) / unit).rounded(.down)))
        while true {
            let b = Double(i) * unit, at = x(b)
            i += 1
            if at > r.maxX || b > end + 1e-6 { break }
            if at < r.minX { continue }
            let whole = abs(b - b.rounded()) < 1e-6
            let isBar = whole && Int(b.rounded()) % bar == 0
            fill(c, CGRect(x: at - (isBar ? 1 : 0.5), y: r.minY, width: isBar ? 2 : 1, height: r.height),
                 UIColor(hex: isBar ? Theme.bar : whole ? Theme.beat : Theme.step))
        }
    }

    func drawRuler(_ c: CGContext, end: Double) {
        let r = CGRect(x: 0, y: 0, width: bounds.width, height: inset.top)
        fill(c, r, UIColor(hex: Theme.line))
        let bar = Double(studio.project.beatsPerBar)
        var skip = 1.0
        while CGFloat(bar * skip) * beatWidth < 34 { skip *= 2 }
        var b = (max(0, beat(at: inset.left)) / (bar * skip)).rounded(.down) * bar * skip
        while x(b) < bounds.maxX, b < end + 1e-6 {
            let at = x(b)
            if at >= inset.left - 0.5 {
                fill(c, CGRect(x: at, y: r.maxY - 10, width: 1, height: 10), UIColor(hex: Theme.dim))
                drawText(String(Int(b / bar) + 1), at: CGPoint(x: at + 4, y: 6), size: 11, color: UIColor(hex: Theme.text), bold: true)
            }
            if beatWidth > 26, skip == 1 {
                for i in 1..<max(2, Int(bar)) where Double(i) < bar && x(b + Double(i)) >= inset.left {
                    fill(c, CGRect(x: x(b + Double(i)), y: r.maxY - 5, width: 1, height: 5), UIColor(hex: Theme.raised))
                }
            }
            b += bar * skip
        }
    }
}
