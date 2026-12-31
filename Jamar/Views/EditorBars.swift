// The strips above the piano roll and above the song.
import SwiftUI
import JamarCore

private let snaps: [(name: String, beats: Double)] = [
    ("Bar", -1), ("1/4", 1), ("1/8", 0.5), ("1/8 triplet", 1.0 / 3), ("1/16", 0.25), ("1/16 triplet", 1.0 / 6), ("1/32", 0.125), ("Off", 0),
]

struct ChipFace: View {
    let icon: String, text: String
    var on = false
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
            if !text.isEmpty { Text(text).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
        }
        .foregroundStyle(Color(hex: on ? Theme.line : Theme.text))
        .padding(.horizontal, 10).frame(height: 36)
        .background(Color(hex: on ? Theme.accent : Theme.raised), in: RoundedRectangle(cornerRadius: 7))
        .fixedSize().contentShape(Rectangle())
    }
}

struct EditorBar: View {
    @Environment(Studio.self) private var studio
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        @Bindable var studio = studio
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(Tool.allCases, id: \.self) { tool in
                        if !(studio.showsDrumGrid && tool == .slice) {
                            IconButton(tool.icon, tool.name, on: studio.tool == tool, size: 36) { studio.tool = tool }
                        }
                    }
                }
                .background(Color(hex: Theme.raised), in: RoundedRectangle(cornerRadius: 7))
                snapMenu
                if !studio.showsDrumGrid { chordMenu; scaleMenu }
                toolsMenu
                if !studio.chosen.isEmpty { IconButton("trash.fill", "Delete the selected notes", tint: Theme.stop, size: 36) { studio.deleteNotes() }.keyboardShortcut(.delete, modifiers: []) }
                Divider().frame(height: 24)
                patternMenu
                if studio.track?.kind == .drums {
                    Button { studio.drumGrid.toggle() } label: { ChipFace(icon: studio.drumGrid ? "square.grid.4x3.fill" : "pianokeys", text: studio.drumGrid ? "Steps" : "Keys") }
                        .buttonStyle(PressStyle()).accessibilityLabel("Switch between steps and keys")
                } else {
                    IconButton("square.on.square.dashed", "Show the notes of other tracks", on: studio.showsGhosts, size: 36) { studio.showsGhosts.toggle() }
                }
                IconButton("chart.bar.fill", "Show velocities", on: studio.showsVelocity, size: 36) { studio.showsVelocity.toggle() }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
        }
        .background(Color(hex: Theme.panel))
        .alert("Name of the pattern", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { studio.renamePattern(name) }
        }
    }

    private var snapMenu: some View {
        Menu {
            ForEach(snaps, id: \.name) { s in
                let beats = s.beats < 0 ? Double(studio.project.beatsPerBar) : s.beats
                Button { studio.snap = beats; if beats > 0, !studio.showsDrumGrid { studio.noteLength = beats } } label: {
                    if studio.snap == beats { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                }
            }
        } label: { ChipFace(icon: "grid", text: snaps.first { ($0.beats < 0 ? Double(studio.project.beatsPerBar) : $0.beats) == studio.snap }?.name ?? "") }
            .accessibilityLabel("Snap to grid")
    }
    private var chordMenu: some View {
        Menu {
            ForEach(NoteTools.chords.indices, id: \.self) { i in
                Button { studio.chord = i; studio.tool = .draw } label: {
                    if studio.chord == i { Label(NoteTools.chords[i].name, systemImage: "checkmark") } else { Text(NoteTools.chords[i].name) }
                }
            }
        } label: { ChipFace(icon: "music.note.list", text: studio.chord == 0 ? "" : NoteTools.chords[studio.chord].name, on: studio.chord != 0) }
            .accessibilityLabel("Draw chords")
    }
    private var scaleMenu: some View { ScaleMenu { ChipFace(icon: "music.quarternote.3", text: studio.project.scale.name == "None" ? "Scale" : ScaleMenu<EmptyView>.name(studio.project.scale)) } }

    private var toolsMenu: some View {
        Menu {
            Section(studio.chosen.isEmpty ? "All notes" : "\(studio.chosen.count) selected") {
                Button("Copy", systemImage: "doc.on.doc") { studio.copyNotes() }
                Button("Paste at the playhead", systemImage: "doc.on.clipboard") { studio.paste() }.disabled(studio.clipboard.isEmpty)
                Button("Repeat", systemImage: "plus.square.on.square") { studio.duplicateNotes() }
                Button("Select All", systemImage: "checkmark.circle") { studio.chosen = Set(studio.pattern?.notes.map(\.id) ?? []) }
            }
            Section {
                Button("Snap to Grid", systemImage: "grid") { let ids = studio.targets, g = studio.snap; studio.editNotes { NoteTools.quantize(&$0, ids, grid: g > 0 ? g : 0.25) } }
                Button("Humanize", systemImage: "hand.wave") { let ids = studio.targets; studio.editNotes { NoteTools.humanize(&$0, ids) } }
                Button("Chop", systemImage: "scissors") {
                    let ids = studio.targets, g = studio.snap; var made: Set<UUID> = []
                    studio.editNotes { made = NoteTools.chop(&$0, ids, grid: g > 0 ? g : 0.25) }
                    if !studio.chosen.isEmpty { studio.chosen = made }
                }
                if !studio.showsDrumGrid {
                    Button("Legato", systemImage: "arrow.right.to.line") { let ids = studio.targets, e = studio.pattern?.length ?? 4; studio.editNotes { NoteTools.legato(&$0, ids, end: e) } }
                    Button("Strum", systemImage: "guitars") { let ids = studio.targets; studio.editNotes { NoteTools.strum(&$0, ids) } }
                    Button("Octave Up", systemImage: "arrow.up") { studio.transpose(12) }
                    Button("Octave Down", systemImage: "arrow.down") { studio.transpose(-12) }
                }
            }
        } label: { ChipFace(icon: "wand.and.stars", text: "Tools") }
            .accessibilityLabel("Note tools")
    }
    private func barCount(_ p: Pattern) -> String {
        let bars = p.length / Double(studio.project.beatsPerBar)
        return bars.formatted(.number.precision(.fractionLength(0...2))) + (bars == 1 ? " bar" : " bars")
    }
    private var patternMenu: some View {
        Menu {
            Button("Rename", systemImage: "pencil") { name = studio.pattern?.name ?? ""; naming = true }
            Button("Twice as Long", systemImage: "arrow.left.and.right") { studio.setPatternLength((studio.pattern?.length ?? 4) * 2) }
            Button("Half as Long", systemImage: "arrow.right.and.line.vertical.and.arrow.left") { studio.setPatternLength((studio.pattern?.length ?? 4) / 2) }
            if let p = studio.pattern, studio.project.uses(of: p.id) > 1 {
                Button("Make This Clip Unique", systemImage: "square.split.2x1") { studio.makeUnique() }
            }
        } label: { ChipFace(icon: "square.stack", text: studio.pattern.map { "\($0.name), \(barCount($0))" } ?? "No pattern") }
            .disabled(studio.pattern == nil).accessibilityLabel("Pattern")
    }
}

struct ScaleMenu<Face: View>: View {
    @Environment(Studio.self) private var studio
    @ViewBuilder let label: () -> Face
    static func name(_ s: Scale) -> String { s.name == "None" ? "None" : String(noteName(s.root + 60).dropLast()) + " " + s.name }
    var body: some View {
        Menu {
            Menu("Key: " + String(noteName(studio.project.scale.root + 60).dropLast())) {
                ForEach(0..<12, id: \.self) { r in Button(String(noteName(r + 60).dropLast())) { studio.edit { $0.scale.root = r } } }
            }
            ForEach(Scale.all.map(\.name), id: \.self) { n in
                Button { studio.edit { $0.scale.name = n } } label: { if studio.project.scale.name == n { Label(n, systemImage: "checkmark") } else { Text(n) } }
            }
        } label: { label() }
            .accessibilityLabel("Scale")
    }
}

struct SongBar: View {
    @Environment(Studio.self) private var studio
    @Binding var sheet: Sheet?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let clip = studio.clip {
                    if clip.pattern != nil { chip("pencil", "Edit") { studio.page = .notes } }
                    chip("plus.square.on.square", "Repeat") { studio.duplicateClip() }
                    chip("scissors", "Split") { studio.splitClip(at: studio.levels.position) }
                    if let p = studio.pattern, studio.project.uses(of: p.id) > 1 { chip("square.split.2x1", "Make unique") { studio.makeUnique() } }
                    if let audio = clip.audio {
                        Menu {
                            ForEach([-12, -6, -3, 0, 3, 6], id: \.self) { db in
                                Button("\(db > 0 ? "+" : "")\(db) dB") { studio.edit { $0.change(clip.id) { $0.gain = pow(10, Double(db) / 20) } } }
                            }
                        } label: { ChipFace(icon: "speaker.wave.2.fill", text: "Volume") }
                            .accessibilityLabel("Volume of \(audio.name)")
                    }
                    chip("trash.fill", "Delete") { studio.deleteClip() }
                } else if let track = studio.track {
                    if track.kind == .audio { chip("mic.fill", "Record") { studio.record() } }
                    else { chip("plus", "New clip") { studio.addClip(on: track.id, at: studio.levels.position) } }
                    if track.kind == .drums { chip("repeat", "Drum loops") { sheet = .loops } }
                    if track.kind != .audio { chip("pianokeys", track.instrument?.name ?? "Instrument") { sheet = .instrument(track.id) } }
                    chip("dial.medium", track.effects.count == 0 ? "Effects" : "Effects (\(track.effects.count))") { sheet = .effects(track.id) }
                } else {
                    Text("Add a track to begin.").font(.system(size: 14)).foregroundStyle(Color(hex: Theme.dim)).frame(height: 36)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
        }
        .background(Color(hex: Theme.panel))
    }
    private func chip(_ icon: String, _ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { ChipFace(icon: icon, text: text) }.buttonStyle(PressStyle())
    }
}
