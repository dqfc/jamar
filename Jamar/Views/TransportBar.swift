// The bar on top: songs, undo, playback, position and what is shown below.
import SwiftUI
import JamarCore

struct TransportBar: View {
    @Environment(Studio.self) private var studio
    let width: CGFloat
    @Binding var sheet: Sheet?

    var body: some View {
        Group {
            if width < 600 {
                VStack(spacing: 6) {
                    HStack(spacing: 6) { menu; undo; title; pages }
                    HStack(spacing: 6) { transport; Spacer(minLength: 2); display; Spacer(minLength: 2); mode }
                }
            } else {
                HStack(spacing: width < 760 ? 4 : 6) {
                    menu; undo
                    if width > 960 { title } else { Spacer(minLength: 0) }
                    transport; display; mode
                    if width > 960 { MasterMeter().frame(width: 90, height: 18) }
                    Spacer(minLength: 0)
                    pages
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Color(hex: Theme.window))
    }

    private var size: CGFloat { width < 420 ? 33 : width < 760 && width >= 600 ? 35 : 38 }

    private var tight: Bool { width < 420 }

    private var menu: some View {
        Menu {
            Button("My Songs", systemImage: "folder") { sheet = .songs }
            Button("Export and Share", systemImage: "square.and.arrow.up") { sheet = .export }
            Button("Drum Loops", systemImage: "circle.grid.3x3") { sheet = .loops }
            Button("Song Settings", systemImage: "metronome") { sheet = .settings }
            Button("About Jamar", systemImage: "info.circle") { sheet = .about }
        } label: { IconFace(icon: "line.3.horizontal", size: size) }
            .accessibilityLabel("Menu")
    }
    @ViewBuilder private var undo: some View {
        IconButton("arrow.uturn.backward", "Undo", size: size) { studio.undo() }.disabled(!studio.canUndo || studio.recording).keyboardShortcut("z", modifiers: .command)
        IconButton("arrow.uturn.forward", "Redo", size: size) { studio.redo() }.disabled(!studio.canRedo || studio.recording).keyboardShortcut("z", modifiers: [.command, .shift])
    }
    private var title: some View {
        Button { sheet = .songs } label: {
            Text(studio.project.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(hex: Theme.text)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: size, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).frame(maxWidth: 200).padding(.horizontal, 4)
        .frame(maxWidth: width < 600 ? .infinity : 200)
    }
    @ViewBuilder private var transport: some View {
        IconButton("backward.end.fill", "Go to the start", size: size) { studio.rewind() }.keyboardShortcut(.return, modifiers: [])
        IconButton(studio.playing ? "stop.fill" : "play.fill", studio.playing ? "Stop" : "Play", on: studio.playing, tint: Theme.go, size: size) { studio.toggle() }
            .keyboardShortcut(.space, modifiers: [])
        IconButton("circle.fill", "Record", on: studio.recording, tint: Theme.stop, size: size) { studio.record() }.keyboardShortcut("r", modifiers: [])
        IconButton("repeat", "Loop", on: studio.project.loopOn, tint: Theme.go, size: size) { studio.edit { $0.loopOn.toggle() } }.disabled(studio.patternMode)
    }
    private var display: some View {
        Button { sheet = .settings } label: {
            HStack(spacing: tight ? 7 : 10) {
                PositionText(small: tight)
                VStack(alignment: .leading, spacing: 0) {
                    Text(studio.project.tempo.formatted(.number.precision(.fractionLength(0...1)))).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    Text("BPM").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(hex: Theme.dim))
                }
                if !tight { Image(systemName: studio.metronome ? "metronome.fill" : "metronome").font(.system(size: 14)).foregroundStyle(Color(hex: studio.metronome ? Theme.accent : Theme.dim)) }
            }
            .foregroundStyle(Color(hex: Theme.go))
            .padding(.horizontal, tight ? 8 : 10).frame(height: size)
            .background(Color(hex: 0x14181B), in: RoundedRectangle(cornerRadius: 7))
            .fixedSize()
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Tempo and song settings")
    }
    // As on the hardware: play the open pattern alone, or the whole song.
    private var mode: some View {
        @Bindable var studio = studio
        return HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { pattern in
                Button { studio.patternMode = pattern } label: {
                    Text(pattern ? "PAT" : "SONG").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(hex: studio.patternMode == pattern ? Theme.line : Theme.dim))
                        .frame(width: pattern ? (tight ? 32 : 36) : (tight ? 42 : 44), height: size)
                        .background(Color(hex: studio.patternMode == pattern ? Theme.accent : Theme.raised))
                }
                .buttonStyle(PressStyle())
                .disabled(pattern && studio.pattern == nil || studio.recording)
                .accessibilityLabel(pattern ? "Play only the open pattern" : "Play the song")
                .accessibilityAddTraits(studio.patternMode == pattern ? .isSelected : [])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
    }
    @ViewBuilder private var pages: some View {
        IconButton("rectangle.split.3x1.fill", "Song", on: studio.page == .song, size: size) { studio.page = .song }
        IconButton(studio.showsDrumGrid ? "square.grid.4x3.fill" : "pianokeys.inverse", studio.showsDrumGrid ? "Step sequencer" : "Piano roll", on: studio.page == .notes, size: size) { studio.page = .notes }
        IconButton("slider.vertical.3", "Mixer", on: studio.page == .mixer, size: size) { studio.page = .mixer }
        IconButton("pianokeys", "Keyboard", on: studio.showsKeys, tint: Theme.go, size: size) { studio.showsKeys.toggle() }
    }
}

struct PositionText: View {
    @Environment(Studio.self) private var studio
    var small = false
    var body: some View {
        let p = max(0, studio.levels.position), bar = Double(studio.project.beatsPerBar)
        let waiting = studio.recording && studio.playing && studio.levels.position < 0
        Text(waiting ? "- \(Int((-studio.levels.position).rounded(.up)))" : "\(Int(p / bar) + 1).\(Int(p.truncatingRemainder(dividingBy: bar)) + 1).\(Int(p.truncatingRemainder(dividingBy: 1) * 4) + 1)")
            .font(.system(size: small ? 16 : 18, weight: .semibold)).monospacedDigit()
            .frame(minWidth: small ? 54 : 62, alignment: .leading)
    }
}

struct MasterMeter: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        VStack(spacing: 3) { LevelBar(level: studio.levels.left); LevelBar(level: studio.levels.right) }.accessibilityHidden(true)
    }
}

// Shows decibels, so that quiet sounds are visible too.
struct LevelBar: View {
    let level: Float
    var tint = Theme.go
    var vertical = false
    private var amount: CGFloat { level <= 0.001 ? 0 : CGFloat(min(1, max(0, 1 + 20 * log10(Double(level)) / 54))) }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: vertical ? .bottom : .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: Theme.line))
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: level > 0.94 ? Theme.stop : tint))
                    .frame(width: vertical ? g.size.width : g.size.width * amount, height: vertical ? g.size.height * amount : g.size.height)
            }
        }
    }
}
