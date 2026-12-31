// The main screen. On a phone one page is shown at a time next to the tracks;
// an iPad has room for the song on top and the piano roll or mixer below it.
import SwiftUI
import JamarCore

struct StudioView: View {
    @Environment(Studio.self) private var studio
    @State private var sheet: Sheet?
    @AppStorage("wideTracks") private var wideTracks = true

    var body: some View {
        @Bindable var studio = studio
        GeometryReader { g in
            let large = g.size.width >= 700 && g.size.height >= 680
            VStack(spacing: 0) {
                TransportBar(width: g.size.width, sheet: $sheet).zIndex(2)
                if large { split(g.size) } else { single(g.size) }
                if studio.showsKeys, studio.track != nil, studio.track?.kind != .audio {
                    KeysPanel().frame(height: large ? 240 : min(230, g.size.height * (g.size.height < 500 ? 0.46 : 0.32))).zIndex(2)
                }
            }
        }
        .background(Color(hex: Theme.window).ignoresSafeArea())
        .foregroundStyle(Color(hex: Theme.text))
        #if targetEnvironment(simulator)
        .onAppear { sheet = SelfCheck.sheet ?? (UserDefaults.standard.string(forKey: "sheet") == "instrument" ? studio.trackID.map(Sheet.instrument) : UserDefaults.standard.string(forKey: "sheet") == "effects" ? studio.trackID.map(Sheet.effects) : nil) }
        #endif
        .sheet(item: $sheet) { sheet in
            content(of: sheet)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color(hex: Theme.window).ignoresSafeArea())
                .foregroundStyle(Color(hex: Theme.text))
                .presentationDragIndicator(.hidden)
                .preferredColorScheme(.dark)
        }
        .onChange(of: studio.arrivals) { sheet = nil }
        .alert("Jamar", isPresented: Binding(get: { studio.message != nil && sheet == nil }, set: { if !$0 { studio.message = nil } })) {
            Button("OK") {}
        } message: { Text(studio.message ?? "") }
    }

    @ViewBuilder private func content(of sheet: Sheet) -> some View {
        Group {
            switch sheet {
            case .songs: SongsView()
            case .export: ExportView()
            case .loops: LoopBrowser()
            case .settings: SettingsView()
            case .about: AboutView()
            case .instrument(let id): InstrumentBrowser(id: id)
            case .effects(let id): EffectsView(id: id)
            }
        }
        .alert("Jamar", isPresented: Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })) {
            Button("OK") {}
        } message: { Text(studio.message ?? "") }
    }

    private func single(_ size: CGSize) -> some View {
        let slim = size.width < 600 || !wideTracks
        return Group {
            if studio.page == .mixer { Mixer(sheet: $sheet) } else {
                HStack(spacing: 0) {
                    TrackList(slim: slim, sheet: $sheet).frame(width: slim ? 68 : 156)
                    divider(size.width >= 600)
                    VStack(spacing: 0) {
                        if studio.page == .song { SongBar(sheet: $sheet).zIndex(1); SongCanvas() }
                        else { EditorBar().zIndex(1); editor }
                    }
                }
            }
        }
    }

    private func split(_ size: CGSize) -> some View {
        let slim = !wideTracks
        return VStack(spacing: 0) {
            SongBar(sheet: $sheet).zIndex(1)
            HStack(spacing: 0) {
                TrackList(slim: slim, sheet: $sheet).frame(width: slim ? 72 : 200)
                divider(true)
                SongCanvas()
            }
            .frame(maxHeight: studio.page == .song ? .infinity : size.height * 0.34)
            if studio.page == .notes { EditorBar().zIndex(1); editor }
            if studio.page == .mixer { Mixer(sheet: $sheet) }
        }
    }

    // The handle between the tracks and the rest makes the track list narrow or wide.
    @ViewBuilder private func divider(_ works: Bool) -> some View {
        if works {
            Button { wideTracks.toggle() } label: {
                Rectangle().fill(Color(hex: Theme.line)).frame(width: 14)
                    .overlay(Capsule().fill(Color(hex: Theme.dim)).frame(width: 4, height: 34)).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle()).accessibilityLabel(wideTracks ? "Make the track list narrow" : "Make the track list wide")
        } else { Rectangle().fill(Color(hex: Theme.line)).frame(width: 2) }
    }

    @ViewBuilder private var editor: some View {
        if studio.pattern != nil { PianoRoll() } else {
            VStack(spacing: 14) {
                if let track = studio.track, track.kind != .audio {
                    Text("“\(track.name)” has no notes here yet.").multilineTextAlignment(.center)
                    Button("New pattern") { studio.addClip(on: track.id, at: studio.patternMode ? 0 : studio.levels.position) }.buttonStyle(BigButtonStyle())
                    if track.kind == .drums { Button("Choose a drum loop") { sheet = .loops }.buttonStyle(BigButtonStyle(tint: Theme.go)) }
                } else {
                    Text(studio.track == nil ? "Add a track to begin." : "Audio tracks have no notes. Record with the red button, or import a sound from My Songs.").multilineTextAlignment(.center)
                }
            }
            .font(.system(size: 16)).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: Theme.outside))
        }
    }
}
