// The song list, exporting, song settings, and the credits.
import SwiftUI
import UniformTypeIdentifiers
import JamarCore

enum Sheet: Identifiable, Hashable {
    case songs, export, loops, settings, about, instrument(UUID), effects(UUID)
    var id: Self { self }
}

struct SongsView: View {
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @State private var songs: [SongInfo] = []
    @State private var importing = false
    @State private var deleting: SongInfo?

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "My songs")
            HStack(spacing: 10) {
                Menu {
                    Button("Empty Song", systemImage: "doc") { studio.create(Templates.empty(name: freeName, catalog: studio.sounds.catalog)); dismiss() }
                    Button("Demo Song", systemImage: "sparkles") { studio.create(Templates.demo(catalog: studio.sounds.catalog)); dismiss() }
                } label: { Label("New song", systemImage: "plus") }
                    .buttonStyle(BigButtonStyle())
                Button { importing = true } label: { Label("Import", systemImage: "square.and.arrow.down") }.buttonStyle(BigButtonStyle(tint: Theme.go))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
            ScrollView {
                LazyVStack(spacing: 8) { ForEach(songs) { row($0) } }.padding(.horizontal, 16)
                Text("Import opens .jamar projects, MIDI files, SoundFonts and sound files.").font(.system(size: 13)).foregroundStyle(Color(hex: Theme.dim)).padding(20)
            }
        }
        .task { studio.saveNow(); songs = studio.store.list() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.jamar, .midi, .soundFont2, .soundFont3, .audio]) { result in
            if case .success(let url) = result { studio.importFile(url); dismiss() }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete Song", role: .destructive) {
                guard let song = deleting else { return }
                studio.store.delete(song.id)
                songs.removeAll { $0.id == song.id }
                if song.id == studio.songID {
                    if let next = songs.first { studio.open(next.id) } else { studio.create(Templates.empty(name: "My Song", catalog: studio.sounds.catalog)); songs = studio.store.list() }
                }
            }
        } message: { Text("This cannot be undone.") }
    }

    private var freeName: String {
        let names = Set(songs.map(\.name))
        return (1...).lazy.map { $0 == 1 ? "My Song" : "My Song \($0)" }.first { !names.contains($0) }!
    }

    private func row(_ song: SongInfo) -> some View {
        let on = song.id == studio.songID
        return HStack(spacing: 12) {
            Button { if !on { studio.open(song.id) }; dismiss() } label: {
                HStack(spacing: 12) {
                    HStack(spacing: 2) { ForEach(Array(song.colors.prefix(6).enumerated()), id: \.offset) { _, c in Rectangle().fill(Color(hex: Theme.track(c))) } }
                        .frame(width: 44, height: 44).background(Color(hex: Theme.line)).clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(on ? studio.project.name : song.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        Text("\(song.tracks) tracks, \(Int(song.tempo)) BPM, \(song.date.formatted(.relative(presentation: .named)))").font(.system(size: 13)).foregroundStyle(Color(hex: Theme.dim)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if on { Text("Open").font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: Theme.accent)) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            Menu {
                Button("Duplicate", systemImage: "plus.square.on.square") {
                    do { _ = try studio.store.duplicate(song.id); songs = studio.store.list() } catch { studio.message = error.localizedDescription }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = song }
            } label: { IconFace(icon: "ellipsis", size: 40) }
                .accessibilityLabel("More for \(song.name)")
        }
        .foregroundStyle(Color(hex: Theme.text))
        .padding(8).background(Color(hex: Theme.panel), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ExportView: View {
    enum Kind: String, CaseIterable { case mp3 = "MP3", wav = "WAV", project = "Jamar project" }
    @Environment(Studio.self) private var studio
    @AppStorage("artist") private var artist = ""
    @AppStorage("bitrate") private var bitrate = 320
    @AppStorage("normalize") private var normalize = true
    @State private var kind = Kind.mp3
    @State private var loopOnly = false
    @State private var withFonts = true
    @State private var progress: Double?
    @State private var result: URL?
    @State private var job: Job?

    // Shared with the background thread that writes the file.
    final class Job: @unchecked Sendable { var cancelled = false }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Export and share")
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Picker("Format", selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    if kind == .project {
                        Text("A .jamar file holds the whole song with its recordings. Open it in Jamar on any device to go on working.").foregroundStyle(Color(hex: Theme.dim))
                        if !fonts.isEmpty { Toggle("Include my SoundFonts (\(fonts.map { $0.deletingPathExtension().lastPathComponent }.joined(separator: ", ")))", isOn: $withFonts) }
                    } else {
                        if kind == .mp3 {
                            line("Quality") { Picker("Quality", selection: $bitrate) { ForEach([128, 192, 256, 320], id: \.self) { Text("\($0) kbit/s").tag($0) } } }
                            line("Artist") { TextField("Optional", text: $artist).multilineTextAlignment(.trailing).frame(maxWidth: 220) }
                        }
                        Toggle("As loud as possible without distortion", isOn: $normalize)
                        if studio.project.loopOn { Toggle("Only the loop", isOn: $loopOnly) }
                    }
                    if let progress {
                        VStack(alignment: .leading, spacing: 10) {
                            ProgressView(value: progress).tint(Color(hex: Theme.accent))
                            HStack { Text("\(Int(progress * 100))%").monospacedDigit(); Spacer(); Button("Cancel") { job?.cancelled = true } }
                        }
                    } else if let result {
                        ShareLink(item: result) { Label("Share or save \(result.lastPathComponent)", systemImage: "square.and.arrow.up").lineLimit(1) }.buttonStyle(BigButtonStyle(tint: Theme.go))
                    } else {
                        Button { start() } label: { Label("Create \(kind == .project ? ".jamar file" : kind.rawValue)", systemImage: "arrow.down.doc.fill") }
                            .buttonStyle(BigButtonStyle()).disabled(kind != .project && studio.project.end <= 0)
                        if kind != .project, studio.project.end <= 0 { Text("The song is still empty.").foregroundStyle(Color(hex: Theme.dim)) }
                    }
                }
                .font(.system(size: 16)).tint(Color(hex: Theme.accent)).padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .onChange(of: settings) { result = nil }
        .onAppear { studio.stop() }
        .onDisappear { job?.cancelled = true }
        .interactiveDismissDisabled(progress != nil)
    }

    private var settings: [String] { [kind.rawValue, artist, String(bitrate), String(normalize), String(loopOnly), String(withFonts)] }
    private var fonts: [URL] { Set(studio.project.tracks.compactMap { $0.instrument?.font }).sorted().compactMap(studio.sounds.file(of:)) }
    private func line<C: View>(_ name: String, @ViewBuilder _ control: () -> C) -> some View { HStack { Text(name); Spacer(); control() } }

    private func start() {
        let project = studio.project, id = studio.songID, store = studio.store, sounds = studio.sounds, job = Job(), kind = kind, fonts = withFonts ? fonts : []
        var options = ExportOptions()
        options.format = kind == .wav ? .wav : .mp3
        options.bitrate = bitrate; options.normalize = normalize; options.artist = artist
        if project.loopOn, loopOnly { options.range = project.loopStart...project.loopEnd }
        let final = options
        let name = project.name.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|\n")).joined(separator: "-")
        let url = URL.temporaryDirectory.appending(path: (name.isEmpty ? "Song" : name) + (kind == .project ? ".jamar" : "." + kind.rawValue.lowercased()))
        self.job = job
        progress = 0
        DispatchQueue.global(qos: .userInitiated).async {
            var made: URL?, problem: String?, shown = 0.0
            do {
                if kind == .project { try store.pack(project, id, fonts: fonts, to: url); made = url }
                else {
                    let done = try Exporter.export(project, sounds: sounds, to: url, options: final) { p in
                        if p - shown >= 0.01 { shown = p; DispatchQueue.main.async { if self.progress != nil { self.progress = p } } }
                        return !job.cancelled
                    }
                    if done { made = url }
                }
            } catch { problem = error.localizedDescription }
            DispatchQueue.main.async { [made, problem] in
                progress = nil
                result = made
                if let problem { studio.message = "The export did not work. \(problem)" }
            }
        }
    }
}

struct SettingsView: View {
    @Environment(Studio.self) private var studio
    @State private var name = ""
    @State private var taps: [Date] = []

    var body: some View {
        @Bindable var studio = studio
        VStack(spacing: 0) {
            SheetHeader(title: "Song settings")
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    line("Name") { TextField("Name", text: $name).multilineTextAlignment(.trailing).onSubmit { studio.rename(name) }.submitLabel(.done) }
                    line("Tempo") {
                        HStack(spacing: 8) {
                            IconButton("minus", "Slower", size: 44) { tempo(studio.project.tempo.rounded() - 1) }
                            Text(studio.project.tempo.formatted(.number.precision(.fractionLength(0...1)))).font(.system(size: 22, weight: .bold)).monospacedDigit().frame(width: 70)
                            IconButton("plus", "Faster", size: 44) { tempo(studio.project.tempo.rounded() + 1) }
                            Button("Tap") { tap() }.buttonStyle(BigButtonStyle()).accessibilityHint("Tap in the rhythm of the song to set the tempo")
                        }
                    }
                    Slider(value: Binding(get: { studio.project.tempo }, set: { v in studio.live { $0.tempo = v.rounded() } }), in: 50...220) { on in on ? studio.begin() : studio.end() }
                        .accessibilityLabel("Tempo")
                    line("Beats per bar") {
                        Picker("Beats per bar", selection: Binding(get: { studio.project.beatsPerBar }, set: { v in studio.edit { $0.beatsPerBar = v } })) { ForEach(2...12, id: \.self) { Text("\($0)").tag($0) } }
                    }
                    line("Swing") {
                        Slider(value: Binding(get: { studio.project.swing }, set: { v in studio.live { $0.swing = v } }), in: 0...1) { on in on ? studio.begin() : studio.end() }.frame(maxWidth: 200)
                        Text("\(Int(studio.project.swing * 100))%").monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                    line("Scale") { ScaleMenu { ChipFace(icon: "music.quarternote.3", text: ScaleMenu<EmptyView>.name(studio.project.scale)) } }
                    Toggle("Metronome", isOn: $studio.metronome)
                    Toggle("Count in before recording", isOn: $studio.countIn)
                    Toggle("Snap recorded notes to the grid", isOn: $studio.recordSnap)
                }
                .font(.system(size: 16)).tint(Color(hex: Theme.accent)).padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .onAppear { name = studio.project.name }
        .onDisappear { if name != studio.project.name { studio.rename(name) } }
    }
    private func line<C: View>(_ name: String, @ViewBuilder _ control: () -> C) -> some View { HStack { Text(name); Spacer(); control() } }
    private func tempo(_ v: Double) { studio.edit { $0.tempo = min(400, max(20, v)) } }
    private func tap() {
        let now = Date()
        if let last = taps.last, now.timeIntervalSince(last) > 2 { taps = [] }
        taps = Array(taps.suffix(7)) + [now]
        if taps.count > 2 { tempo((60 * Double(taps.count - 1) / now.timeIntervalSince(taps[0])).rounded()) }
    }
}

struct AboutView: View {
    private var credits: String { Bundle.main.url(forResource: "Credits", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "About Jamar")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))").foregroundStyle(Color(hex: Theme.dim))
                    Text(credits).textSelection(.enabled)
                }
                .font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
    }
}
