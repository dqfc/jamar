// Colours and controls. Slate and orange, with one bright colour per track.
import SwiftUI
import JamarCore

enum Theme {
    static let window = 0x262B30, panel = 0x31383F, raised = 0x434C55, line = 0x1B1F23
    static let text = 0xE8ECEF, dim = 0xA3AEB7
    static let accent = 0xFF9A3C, go = 0x9FE07A, stop = 0xF0605A
    // the piano roll
    static let whiteRow = 0x3A464F, blackRow = 0x313C44, outside = 0x262D33
    static let step = 0x33404A, beat = 0x27323A, bar = 0x151B20

    static let tracks = [0xFFB04D, 0x9FE07A, 0x6CC7F5, 0xC79BFF, 0xFF8FA8, 0x5FDCC0, 0xF2E063, 0x8EA8FF, 0xFF7F5C, 0xD3DCE3]
    static func track(_ index: Int) -> Int { tracks[((index % tracks.count) + tracks.count) % tracks.count] }
}

extension Color {
    init(hex: Int) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}
extension UIColor {
    convenience init(hex: Int, alpha: CGFloat = 1) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    // Mixes with black (below 0) or white (above 0).
    static func shade(_ hex: Int, _ amount: Double) -> UIColor {
        func mix(_ c: Int) -> CGFloat { let v = Double(c) / 255; return CGFloat(amount < 0 ? v * (1 + amount) : v + (1 - v) * amount) }
        return UIColor(red: mix(hex >> 16 & 255), green: mix(hex >> 8 & 255), blue: mix(hex & 255), alpha: 1)
    }
}

// A square button with a symbol, for the bars.
struct IconButton: View {
    let icon: String, label: String
    var on = false
    var tint = Theme.accent
    var size: CGFloat = 38
    let action: () -> Void

    init(_ icon: String, _ label: String, on: Bool = false, tint: Int = Theme.accent, size: CGFloat = 38, action: @escaping () -> Void) {
        self.icon = icon; self.label = label; self.on = on; self.tint = tint; self.size = size; self.action = action
    }

    var body: some View {
        Button(action: action) { IconFace(icon: icon, on: on, tint: tint, size: size) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(label)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct IconFace: View {
    let icon: String
    var on = false
    var tint = Theme.accent
    var size: CGFloat = 38
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Color(hex: on ? Theme.line : Theme.text))
            .frame(width: size, height: size)
            .background(Color(hex: on ? tint : Theme.raised), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}

// Text on a coloured button.
struct BigButtonStyle: ButtonStyle {
    var tint = Theme.accent
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color(hex: Theme.line))
            .padding(.horizontal, 18).frame(minHeight: 46)
            .background(Color(hex: tint), in: RoundedRectangle(cornerRadius: 9))
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

// A round knob: drag up or down, double tap to reset.
struct Knob: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    var reset: Double
    var logarithmic = false
    var size: CGFloat = 44
    var tint = Theme.accent
    let text: (Double) -> String
    let begin: () -> Void
    let change: (Double) -> Void
    let end: () -> Void
    @State private var startAt: Double?

    private func fraction(_ v: Double) -> Double {
        logarithmic ? log(v / range.lowerBound) / log(range.upperBound / range.lowerBound) : (v - range.lowerBound) / (range.upperBound - range.lowerBound)
    }
    private func amount(_ f: Double) -> Double {
        let f = min(1, max(0, f))
        return logarithmic ? range.lowerBound * pow(range.upperBound / range.lowerBound, f) : range.lowerBound + f * (range.upperBound - range.lowerBound)
    }

    var body: some View {
        let f = min(1, max(0, fraction(value)))
        VStack(spacing: 3) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Color(hex: Theme.line), style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * f).stroke(Color(hex: tint), style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(135))
                Circle().fill(Color(hex: Theme.raised)).padding(6)
                Capsule().fill(Color(hex: Theme.text)).frame(width: 3, height: size * 0.24).offset(y: -size * 0.2).rotationEffect(.degrees(-135 + 270 * f))
            }
            .frame(width: size, height: size)
            if !title.isEmpty { Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Color(hex: Theme.dim)).lineLimit(1) }
            Text(text(value)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Color(hex: Theme.text)).lineLimit(1)
        }
        .frame(minWidth: size + 10)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { begin(); change(reset); end() }
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { drag in
                if startAt == nil { startAt = fraction(value); begin() }
                change(amount((startAt ?? 0) + Double(drag.translation.width - drag.translation.height) / 180))
            }
            .onEnded { _ in startAt = nil; end() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(text(value))
        .accessibilityAdjustableAction { direction in
            begin(); change(amount(f + (direction == .increment ? 0.05 : -0.05))); end()
        }
    }
}

// The title and close button on top of every sheet.
struct SheetHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            Text(title).font(.system(size: 20, weight: .bold))
            Spacer()
            IconButton("xmark", "Close") { dismiss() }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}
