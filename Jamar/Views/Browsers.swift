// Choosing sounds: the instrument plugins, and the drum loops.
import SwiftUI
import UniformTypeIdentifiers
import JamarCore

struct InstrumentBrowser: View {
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var across
    let id: UUID
    @State private var plugins: [Plugin] = []
    @State private var open = ""
    @State private var search = ""
    @State private var adding = false
    @State private var removing: String?

    private var track: Track? { studio.project.tracks.first { $0.id == id } }
    private var plugin: Plugin? { plugins.first { $0.id == open } ?? plugins.first }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Instrument")
            HStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(plugins) { tile($0) }
                        Button { adding = true } label: {
                            VStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 18, weight: .bold)); Text("Add SoundFont").font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center) }
                                .foregroundStyle(Color(hex: Theme.dim)).frame(maxWidth: .infinity, minHeight: 70)
                                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: Theme.raised), lineWidth: 1.5)).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                    .padding(8)
                }
                .frame(width: across == .compact ? 118 : 230)
                if let plugin { panel(plugin) }
            }
        }
        .task {
            studio.soundsChanged()
            load()
            let font = track?.instrument?.font
            open = track?.kind == .drums && (font.map(SoundLibrary.isBundled) ?? true) ? "drums"
                : font == InstrumentRef.jamar ? "synths" : font == InstrumentRef.generalUser ? "gs" : font.map { "sf " + $0 } ?? "synths"
        }
        .onChange(of: studio.fonts) { load() }
        .fileImporter(isPresented: $adding, allowedContentTypes: [.soundFont2, .soundFont3], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { for url in urls { studio.importFile(url) }; if let last = studio.fonts.last { open = "sf " + last } }
        }
        .confirmationDialog("Remove “\(removing ?? "")” from Jamar?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove SoundFont", role: .destructive) { if let font = removing { studio.sounds.remove(font); studio.soundsChanged() } }
        } message: { Text("Songs that use it play without its sounds until you add it again.") }
    }

    private func load() { plugins = Plugins.all(studio.sounds, added: studio.fonts) }

    private func tile(_ p: Plugin) -> some View {
        let on = p.id == plugin?.id
        return Button { open = p.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: p.icon).font(.system(size: 20, weight: .semibold))
                Text(p.name).font(.system(size: 13, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                if across != .compact { Text(p.about).font(.system(size: 12)).multilineTextAlignment(.leading) }
                Text("\(p.count) sounds").font(.system(size: 11, weight: .medium)).opacity(0.8)
            }
            .foregroundStyle(Color(hex: on ? Theme.line : Theme.text))
            .padding(.vertical, 10).padding(.horizontal, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: on ? p.color : Theme.raised), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .contextMenu { if p.id.hasPrefix("sf ") { Button("Remove SoundFont", systemImage: "trash", role: .destructive) { removing = p.name } } }
    }

    // The front of a plugin: its presets by group.
    private func panel(_ p: Plugin) -> some View {
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                TextField("Search \(p.name)", text: $search)
                    .textFieldStyle(.plain).autocorrectionDisabled().font(.system(size: 16))
                    .padding(.horizontal, 12).frame(height: 40).background(Color(hex: Theme.line), in: RoundedRectangle(cornerRadius: 8)).padding(8)
                if search.isEmpty, p.groups.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(p.groups) { g in
                                Button { withAnimation { reader.scrollTo("group " + g.name, anchor: .top) } } label: {
                                    Text(g.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: Theme.text))
                                        .padding(.horizontal, 12).frame(height: 34).background(Color(hex: Theme.raised), in: Capsule())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .padding(.horizontal, 8).padding(.bottom, 8)
                    }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(p.groups) { g in
                            let found = search.isEmpty ? g.presets : g.presets.filter { $0.name.localizedCaseInsensitiveContains(search) }
                            if !found.isEmpty {
                                Text(g.name).font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: p.color))
                                    .padding(.top, 12).padding(.leading, 12).id("group " + g.name)
                                ForEach(found, id: \.self) { row($0, p.color) }
                            }
                        }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .background(Color(hex: Theme.panel))
    }
    private func row(_ ref: InstrumentRef, _ color: Int) -> some View {
        let now = track?.instrument, on = now?.font == ref.font && now?.bank == ref.bank && now?.preset == ref.preset
        return Button {
            if on { dismiss(); return }                      // the second tap closes the browser
            studio.setInstrument(ref, for: id)
            studio.audition(ref)
        } label: {
            HStack {
                Text(ref.name).font(.system(size: 16, weight: on ? .bold : .regular)).lineLimit(1)
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)) }
            }
            .foregroundStyle(Color(hex: on ? Theme.line : Theme.text))
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(on ? Color(hex: color) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct LoopBrowser: View {
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @State private var tempoToo = false

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Drum loops")
            Toggle("Also change the song to the loop's tempo", isOn: $tempoToo).font(.system(size: 15)).tint(Color(hex: Theme.accent)).padding(.horizontal, 16).padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(groups, id: \.self) { group in
                        Text(group).font(.system(size: 14, weight: .bold)).foregroundStyle(Color(hex: Theme.accent)).padding(.top, 10)
                        ForEach(DrumLoop.all.filter { $0.group == group }) { row($0) }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
        .onDisappear { if studio.trying != nil { studio.tryOut(nil) } }
    }
    private var groups: [String] { DrumLoop.all.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } } }

    private func row(_ loop: DrumLoop) -> some View {
        let on = studio.trying?.name == loop.name
        return HStack(spacing: 12) {
            IconButton(on ? "stop.fill" : "play.fill", on ? "Stop" : "Listen to \(loop.name)", on: on, tint: Theme.go, size: 44) { studio.tryOut(on ? nil : loop) }
            VStack(alignment: .leading, spacing: 1) {
                Text(loop.name).font(.system(size: 16, weight: .semibold))
                Text("\(Int(loop.tempo)) BPM, \(Int(loop.length / 4)) \(loop.length > 4 ? "bars" : "bar")").font(.system(size: 13)).foregroundStyle(Color(hex: Theme.dim))
            }
            Spacer()
            Button("Add") {
                if studio.trying != nil { studio.tryOut(nil) }
                studio.add(loop)
                if tempoToo { studio.edit { $0.tempo = loop.tempo } }
                dismiss()
            }
            .buttonStyle(BigButtonStyle()).accessibilityLabel("Add \(loop.name)")
        }
        .padding(8).background(Color(hex: Theme.panel), in: RoundedRectangle(cornerRadius: 10))
    }
}

extension UTType {
    static let jamar = UTType(exportedAs: "io.github.dqfc.jamar.project")
    static let soundFont2 = UTType(filenameExtension: "sf2") ?? .data
    static let soundFont3 = UTType(filenameExtension: "sf3") ?? .data
}
