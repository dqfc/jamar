// The tracks on the left, one box each.
import SwiftUI
import JamarCore

struct TrackList: View {
    @Environment(Studio.self) private var studio
    let slim: Bool
    @Binding var sheet: Sheet?
    @State private var dragFrom: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if !slim { Text("Tracks").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: Theme.dim)) }
                Spacer(minLength: 0)
                AddTrackMenu(sheet: $sheet) {
                    Label("Add track", systemImage: "plus").labelStyle(.iconOnly).font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color(hex: Theme.accent)).frame(width: 44, height: SongCanvasView.rulerHeight).contentShape(Rectangle())
                }
            }
            .padding(.leading, slim ? 0 : 10)
            .frame(height: SongCanvasView.rulerHeight)
            .background(Color(hex: Theme.line))
            .zIndex(1)

            GeometryReader { g in
                VStack(spacing: 0) {
                    ForEach(Array(studio.project.tracks.enumerated()), id: \.element.id) { i, track in
                        TrackBox(track: track, index: i, picked: track.id == studio.trackID, slim: slim, sheet: $sheet)
                            .frame(height: SongCanvasView.trackHeight)
                    }
                    AddTrackMenu(sheet: $sheet) {
                        HStack { Image(systemName: "plus"); if !slim { Text("Add track") } }
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: Theme.dim))
                            .frame(maxWidth: .infinity, minHeight: 60).contentShape(Rectangle())
                    }
                }
                .offset(y: -studio.trackScroll)
                .frame(width: g.size.width, height: g.size.height, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 10)
                    .onChanged { d in
                        if dragFrom == nil { dragFrom = studio.trackScroll }
                        let most = max(0, CGFloat(studio.project.tracks.count) * SongCanvasView.trackHeight + 70 - g.size.height)
                        studio.trackScroll = min(most, max(0, (dragFrom ?? 0) - d.translation.height))
                    }
                    .onEnded { _ in dragFrom = nil })
            }
        }
        .background(Color(hex: Theme.window))
    }
}

struct AddTrackMenu<Face: View>: View {
    @Environment(Studio.self) private var studio
    @Binding var sheet: Sheet?
    @ViewBuilder let label: () -> Face
    var body: some View {
        Menu {
            Button("Instrument", systemImage: "pianokeys") { add(.instrument) }
            Button("Drums", systemImage: "circle.grid.3x3.fill") { add(.drums) }
            Button("Drum Loop", systemImage: "repeat") { sheet = .loops }
            Button("Audio, to record or import", systemImage: "mic.fill") { studio.addTrack(.audio) }
        } label: { label() }
            .accessibilityLabel("Add track")
    }
    private func add(_ kind: Track.Kind) {
        let count = studio.project.tracks.count
        studio.addTrack(kind)
        if studio.project.tracks.count > count, let id = studio.trackID { sheet = .instrument(id) }
    }
}

private struct TrackBox: View {
    @Environment(Studio.self) private var studio
    let track: Track, index: Int, picked: Bool, slim: Bool
    @Binding var sheet: Sheet?
    @State private var naming = false
    @State private var name = ""

    private var icon: String { track.kind == .drums ? "circle.grid.3x3.fill" : track.kind == .audio ? "waveform" : "pianokeys" }

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color(hex: Theme.track(track.color))).frame(width: 5)
            if slim {
                VStack(spacing: 3) {
                    Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Color(hex: Theme.track(track.color)))
                    Text(track.name).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    TrackLevel(index: index, tint: Theme.track(track.color)).frame(height: 3)
                }
                .frame(maxWidth: .infinity).padding(.trailing, 5)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Color(hex: Theme.track(track.color)))
                        Text(track.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 5) {
                        small("M", "Mute", track.mute, Theme.stop) { studio.edit(track: track.id) { $0.mute.toggle() } }
                        small("S", "Solo", track.solo, Theme.go) { studio.edit(track: track.id) { $0.solo.toggle() } }
                        TrackLevel(index: index, tint: Theme.track(track.color)).frame(height: 5)
                    }
                }
                .padding(.trailing, 8)
            }
        }
        .foregroundStyle(Color(hex: Theme.text))
        .frame(maxHeight: .infinity)
        .background(Color(hex: picked ? Theme.raised : Theme.panel))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: Theme.line)).frame(height: 1) }
        .opacity(studio.project.isHeard(track) ? 1 : 0.6)
        .contentShape(Rectangle())
        .onTapGesture {
            // Tapping the selected track opens its instrument.
            if picked { sheet = track.kind == .audio ? .effects(track.id) : .instrument(track.id) } else { studio.select(track: track.id) }
        }
        .contextMenu { TrackMenu(track: track, sheet: $sheet) { name = track.name; naming = true } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .alert("Name of the track", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if !name.isEmpty { studio.edit(track: track.id) { $0.name = name } } }
        }
    }
    private func small(_ text: String, _ label: String, _ on: Bool, _ tint: Int, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: on ? Theme.line : Theme.dim))
                .frame(width: 30, height: 24).background(Color(hex: on ? tint : Theme.line), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct TrackMenu: View {
    @Environment(Studio.self) private var studio
    let track: Track
    @Binding var sheet: Sheet?
    let rename: () -> Void
    var body: some View {
        if track.kind != .audio { Button("Instrument", systemImage: "pianokeys") { sheet = .instrument(track.id) } }
        Button("Effects", systemImage: "dial.medium") { sheet = .effects(track.id) }
        Button("Rename", systemImage: "pencil") { rename() }
        Menu("Colour", systemImage: "paintpalette") {
            ForEach(Theme.tracks.indices, id: \.self) { i in
                Button(["Amber", "Green", "Blue", "Violet", "Pink", "Teal", "Yellow", "Indigo", "Coral", "Silver"][i]) { studio.edit(track: track.id) { $0.color = i } }
            }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") { studio.duplicateTrack(track.id) }
        Button("Move Up", systemImage: "arrow.up") { studio.moveTrack(track.id, by: -1) }
        Button("Move Down", systemImage: "arrow.down") { studio.moveTrack(track.id, by: 1) }
        Divider()
        Button("Delete Track", systemImage: "trash", role: .destructive) { studio.deleteTrack(track.id) }
    }
}

struct TrackLevel: View {
    @Environment(Studio.self) private var studio
    let index: Int, tint: Int
    var vertical = false
    var body: some View { LevelBar(level: index < studio.levels.tracks.count ? studio.levels.tracks[index] : 0, tint: tint, vertical: vertical).accessibilityHidden(true) }
}
