// The instruments as plugins: each SoundFont is one, with its presets in groups.
import Foundation
import JamarCore

struct Plugin: Identifiable {
    struct Group: Identifiable { let name: String, presets: [InstrumentRef]; var id: String { name } }
    let id: String, name: String, about: String, icon: String, color: Int
    let groups: [Group]
    var count: Int { groups.reduce(0) { $0 + $1.presets.count } }
}

enum Plugins {
    private static let families = ["Piano", "Bells & Mallets", "Organ", "Guitar", "Bass", "Strings", "Ensemble", "Brass", "Reed", "Pipe",
                                   "Synth Lead", "Synth Pad", "Synth Effects", "World", "Percussive", "Sound Effects"]

    static func all(_ sounds: SoundLibrary, added: [String]) -> [Plugin] {
        let catalog = sounds.catalog
        func ref(_ s: Catalog.Sound) -> InstrumentRef { InstrumentRef(font: catalog.font, bank: s.bank, preset: s.preset, name: s.name) }
        let synths = catalog.categories.filter { $0 != "Drums" }.map { c in Plugin.Group(name: c, presets: catalog.sounds.filter { $0.category == c }.map(ref)) }
        let general = groups(InstrumentRef.generalUser, sounds)
        var kits = general.filter { $0.name == "Drum Kits" }
        kits.insert(Plugin.Group(name: "Drum Machines", presets: catalog.sounds.filter { $0.drums == true }.map(ref)), at: 0)

        var out = [
            Plugin(id: "synths", name: "Jamar Synths", about: "Leads, basses, kicks, plucks and pads", icon: "waveform.path", color: 0xFF9A3C, groups: synths),
            Plugin(id: "drums", name: "Drum Kits", about: "Machines and acoustic kits", icon: "circle.grid.3x3.fill", color: 0xF2E063, groups: kits),
            Plugin(id: "gs", name: "GeneralUser GS", about: "Every instrument of an orchestra and a band", icon: "pianokeys", color: 0x6CC7F5, groups: general),
        ]
        for name in added {
            out.append(Plugin(id: "sf " + name, name: name, about: "Your SoundFont", icon: "square.stack.3d.up.fill", color: 0xC79BFF, groups: groups(name, sounds, by: false)))
        }
        return out
    }

    private static func groups(_ font: String, _ sounds: SoundLibrary, by family: Bool = true) -> [Plugin.Group] {
        guard let presets = sounds.font(named: font)?.presets else { return [] }
        func refs(_ list: [SoundFont.Preset]) -> [InstrumentRef] {
            list.sorted { ($0.number, $0.bank) < ($1.number, $1.bank) }.map { InstrumentRef(font: font, bank: $0.bank, preset: $0.number, name: $0.name) }
        }
        let kits = presets.filter { $0.bank >= 120 }, tones = presets.filter { $0.bank < 120 }
        var out = family
            ? families.enumerated().map { i, name in Plugin.Group(name: name, presets: refs(tones.filter { $0.number / 8 == i })) }
            : [Plugin.Group(name: "Presets", presets: refs(tones))]
        out.append(Plugin.Group(name: "Drum Kits", presets: refs(kits)))
        return out.filter { !$0.presets.isEmpty }
    }
}
