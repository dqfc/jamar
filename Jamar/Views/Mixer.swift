// The mixer, and the effects of a track.
import SwiftUI
import JamarCore

func decibels(_ v: Double) -> String { v < 0.001 ? "Off" : (20 * log10(v)).formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) }

struct Mixer: View {
    @Environment(Studio.self) private var studio
    @Binding var sheet: Sheet?
    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(studio.project.tracks.enumerated()), id: \.element.id) { i, track in Strip(track: track, index: i, sheet: $sheet) }
                }
                .padding(2)
            }
            VStack(spacing: 6) {
                Text("Master").font(.system(size: 13, weight: .bold)).frame(height: 28)
                Fader(value: studio.project.masterVolume, tint: Theme.accent, label: "Master volume",
                      begin: studio.begin, change: { v in studio.live { $0.masterVolume = v } }, end: studio.end) {
                    HStack(spacing: 3) { MasterLevel(right: false); MasterLevel(right: true) }
                }
                Text(decibels(studio.project.masterVolume)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            .padding(8).frame(width: 92).frame(maxHeight: .infinity)
            .background(Color(hex: Theme.raised))
        }
        .foregroundStyle(Color(hex: Theme.text))
        .background(Color(hex: Theme.line))
    }
}

private struct MasterLevel: View {
    @Environment(Studio.self) private var studio
    let right: Bool
    var body: some View { LevelBar(level: right ? studio.levels.right : studio.levels.left, vertical: true).frame(width: 7) }
}

private struct Strip: View {
    @Environment(Studio.self) private var studio
    let track: Track, index: Int
    @Binding var sheet: Sheet?
    var body: some View {
        let color = Theme.track(track.color)
        VStack(spacing: 6) {
            Button { studio.select(track: track.id); if track.kind != .audio { sheet = .instrument(track.id) } } label: {
                Text(track.name).font(.system(size: 12, weight: .bold)).lineLimit(1).foregroundStyle(Color(hex: Theme.line))
                    .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 28)
                    .background(Color(hex: color), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(PressStyle())
            Knob(title: "", value: track.pan, range: -1...1, reset: 0, size: 34, tint: color,
                 text: { abs($0) < 0.02 ? "C" : ($0 < 0 ? "L" : "R") + String(Int((abs($0) * 100).rounded())) },
                 begin: studio.begin, change: { v in studio.live(track: track.id) { $0.pan = abs(v) < 0.03 ? 0 : v } }, end: studio.end)
                .accessibilityLabel("Pan of \(track.name)")
            Button { sheet = .effects(track.id) } label: {
                Text(track.effects.count == 0 ? "FX" : "FX \(track.effects.count)").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(hex: track.effects.count == 0 ? Theme.dim : Theme.line)).frame(maxWidth: .infinity, minHeight: 28)
                    .background(Color(hex: track.effects.count == 0 ? Theme.line : Theme.accent), in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(PressStyle()).accessibilityLabel("Effects of \(track.name)")
            Fader(value: track.volume, tint: color, label: "Volume of \(track.name)",
                  begin: studio.begin, change: { v in studio.live(track: track.id) { $0.volume = v } }, end: studio.end) {
                TrackLevel(index: index, tint: Theme.go, vertical: true).frame(width: 7)
            }
            Text(decibels(track.volume)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Color(hex: Theme.dim))
            HStack(spacing: 4) {
                toggle("M", "Mute", track.mute, Theme.stop) { $0.mute.toggle() }
                toggle("S", "Solo", track.solo, Theme.go) { $0.solo.toggle() }
            }
        }
        .padding(6).frame(width: 82).frame(maxHeight: .infinity)
        .background(Color(hex: track.id == studio.trackID ? Theme.raised : Theme.panel))
    }
    private func toggle(_ text: String, _ label: String, _ on: Bool, _ tint: Int, _ change: @escaping (inout Track) -> Void) -> some View {
        Button { studio.edit(track: track.id, change) } label: {
            Text(text).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: on ? Theme.line : Theme.dim))
                .frame(maxWidth: .infinity, minHeight: 30).background(Color(hex: on ? tint : Theme.line), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// A vertical fader with a meter. It moves with the finger rather than jumping to it.
struct Fader<Meter: View>: View {
    let value: Double, tint: Int, label: String
    let begin: () -> Void, change: (Double) -> Void, end: () -> Void
    @ViewBuilder let meter: () -> Meter
    @State private var from: Double?
    private let most = 1.25

    // Finer near the top, where it matters.
    private func place(_ v: Double) -> Double { sqrt(max(0, v) / most) }
    var body: some View {
        GeometryReader { g in
            let cap: CGFloat = 26, run = max(1, g.size.height - cap), at = CGFloat(place(value))
            HStack(spacing: 5) {
                meter()
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: Theme.line)).frame(width: 6)
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: tint)).frame(width: 6, height: at * run + cap / 2)
                    Rectangle().fill(Color(hex: Theme.dim)).frame(width: 22, height: 1).offset(y: -(CGFloat(place(1)) * run + cap / 2))
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xC9D1D7)).frame(width: 34, height: cap)
                        .overlay(Rectangle().fill(Color(hex: Theme.line)).frame(height: 2)).offset(y: -at * run)
                }
                .frame(width: 38)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { begin(); change(0.8); end() }
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { d in
                    if from == nil { from = place(value); begin() }
                    let p = min(1, max(0, (from ?? 0) - Double(d.translation.height / run)))
                    change(p * p * most)
                }
                .onEnded { _ in from = nil; end() })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(decibels(value) + " dB")
        .accessibilityAdjustableAction { d in begin(); let p = min(1, max(0, place(value) + (d == .increment ? 0.05 : -0.05))); change(p * p * most); end() }
    }
}

struct EffectsView: View {
    @Environment(Studio.self) private var studio
    let id: UUID

    var body: some View {
        if let track = studio.project.tracks.first(where: { $0.id == id }) {
            let e = track.effects
            VStack(spacing: 0) {
                SheetHeader(title: "Effects of \(track.name)")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], spacing: 10) {
                        card("Equalizer", \.eq.on, e.eq.on) {
                            knob("Low", \.eq.low, e.eq.low, -18...18, 0, db); knob("Mid", \.eq.mid, e.eq.mid, -18...18, 0, db); knob("High", \.eq.high, e.eq.high, -18...18, 0, db)
                        }
                        card("Filter", \.filter.on, e.filter.on) {
                            Menu {
                                ForEach([Effects.Filter.Mode.low, .high, .band], id: \.self) { m in Button(modeName(m)) { studio.edit(track: id) { $0.effects.filter.mode = m } } }
                            } label: { ChipFace(icon: "line.diagonal", text: modeName(e.filter.mode)) }.accessibilityLabel("Filter type")
                            knob("Cutoff", \.filter.cutoff, e.filter.cutoff, 40...18000, 2000, hertz, log: true); knob("Resonance", \.filter.resonance, e.filter.resonance, 0...1, 0.3, percent)
                        }
                        card("Distortion", \.drive.on, e.drive.on) {
                            knob("Drive", \.drive.amount, e.drive.amount, 0...1, 0.35, percent); knob("Tone", \.drive.tone, e.drive.tone, 0...1, 0.7, percent); knob("Mix", \.drive.mix, e.drive.mix, 0...1, 1, percent)
                        }
                        card("Compressor", \.comp.on, e.comp.on) {
                            knob("Threshold", \.comp.threshold, e.comp.threshold, -50...0, -18, db); knob("Ratio", \.comp.ratio, e.comp.ratio, 1...20, 4, { "\($0.formatted(.number.precision(.fractionLength(1)))):1" }); knob("Gain", \.comp.gain, e.comp.gain, 0...24, 3, db)
                        }
                        card("Chorus", \.chorus.on, e.chorus.on) {
                            knob("Rate", \.chorus.rate, e.chorus.rate, 0.05...8, 0.6, { "\($0.formatted(.number.precision(.fractionLength(2)))) Hz" }, log: true); knob("Depth", \.chorus.depth, e.chorus.depth, 0...1, 0.5, percent); knob("Mix", \.chorus.mix, e.chorus.mix, 0...1, 0.5, percent)
                        }
                        card("Delay", \.delay.on, e.delay.on) {
                            Menu {
                                ForEach(times, id: \.beats) { t in Button(t.name) { studio.edit(track: id) { $0.effects.delay.beats = t.beats } } }
                            } label: { ChipFace(icon: "clock", text: times.first { abs($0.beats - e.delay.beats) < 0.001 }?.name ?? "") }.accessibilityLabel("Delay time")
                            knob("Feedback", \.delay.feedback, e.delay.feedback, 0...0.95, 0.4, percent); knob("Mix", \.delay.mix, e.delay.mix, 0...1, 0.3, percent)
                        }
                        card("Reverb", \.reverb.on, e.reverb.on) {
                            knob("Size", \.reverb.size, e.reverb.size, 0...1, 0.6, percent); knob("Damping", \.reverb.damp, e.reverb.damp, 0...1, 0.4, percent); knob("Mix", \.reverb.mix, e.reverb.mix, 0...1, 0.3, percent)
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 20)
                }
            }
        }
    }

    private let times: [(name: String, beats: Double)] = [("1/2", 2), ("1/4 dotted", 1.5), ("1/4", 1), ("1/8 dotted", 0.75), ("1/8", 0.5), ("1/8 triplet", 1.0 / 3), ("1/16", 0.25)]
    private func db(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) + " dB" }
    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func hertz(_ v: Double) -> String { v < 1000 ? "\(Int(v)) Hz" : (v / 1000).formatted(.number.precision(.fractionLength(1))) + " kHz" }
    private func modeName(_ m: Effects.Filter.Mode) -> String { m == .low ? "Low-pass" : m == .high ? "High-pass" : "Band-pass" }

    private func card<C: View>(_ name: String, _ path: WritableKeyPath<Effects, Bool>, _ on: Bool, @ViewBuilder _ knobs: () -> C) -> some View {
        VStack(spacing: 10) {
            Toggle(name, isOn: Binding(get: { on }, set: { v in studio.edit(track: id) { $0.effects[keyPath: path] = v } }))
                .font(.system(size: 16, weight: .bold)).tint(Color(hex: Theme.accent))
            HStack(spacing: 14) { knobs() }.frame(maxWidth: .infinity).opacity(on ? 1 : 0.45).disabled(!on)
        }
        .padding(12)
        .background(Color(hex: Theme.panel), in: RoundedRectangle(cornerRadius: 10))
    }
    private func knob(_ name: String, _ path: WritableKeyPath<Effects, Double>, _ value: Double, _ range: ClosedRange<Double>, _ reset: Double,
                      _ text: @escaping (Double) -> String, log: Bool = false) -> some View {
        Knob(title: name, value: value, range: range, reset: reset, logarithmic: log, size: 50, text: text, begin: studio.begin,
             change: { v in studio.live(track: id) { $0.effects[keyPath: path] = v } }, end: studio.end)
    }
}
