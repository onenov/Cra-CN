import CraEngine
import Foundation

/// Settings ▸ Profiles ▸ "Check spelling while typing" (#715): Chromium's per-profile
/// browser.enable_spellchecking (CraCore SpellCheck), read live or from the profile's Preferences
/// file, written while the profile is loaded. The profile's tab containers follow it (#3253).
@MainActor
enum SpellCheckSetting {
    private static var listening = false

    /// `profilePath`: the Chromium profile folder, nil for Default.
    static func isOn(profilePath: String?) -> Bool {
        if let json = CraEngineRuntime.preference(SpellCheck.pref, forProfile: profilePath) { return SpellCheck.isOn(prefJSON: json) }
        let folder = profilePath.map { URL(fileURLWithPath: $0) } ?? AppPaths.chromiumCache.appendingPathComponent("Default")
        return (try? Data(contentsOf: folder.appendingPathComponent("Preferences"))).map(SpellCheck.isOn(preferencesFile:)) ?? true
    }

    /// False when Chromium hasn't loaded the profile (no space uses it yet).
    @discardableResult
    static func set(_ on: Bool, profilePath: String?) -> Bool {
        let ok = CraEngineRuntime.setPreference(SpellCheck.pref, json: SpellCheck.json(on: on), forProfile: profilePath)
        CraLog.note("spell check \(on ? "on" : "off") in \(profilePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Default"): \(ok ? "set" : "not loaded")")
        return ok
    }

    /// Every loaded container takes its profile's choice, and one that loads later takes it then. Run at launch, when the
    /// switch changes and on each minute's pass, which reaches a container that moved to another profile.
    static func applyToContainers(store: SidebarStore) {
        if !listening {
            listening = true
            ProfileLoads.add { [weak store] path in
                guard let store, let c = store.tabContainers.first(where: { store.containerPath($0) == path }) else { return }
                follow(c, store: store)
            }
        }
        for c in store.tabContainers where CraEngineRuntime.loadState(ofProfile: store.containerPath(c)) == 2 { follow(c, store: store) }
    }

    private static func follow(_ c: TabContainer, store: SidebarStore) {
        let path = store.containerPath(c)
        let on = isOn(profilePath: store.profilePath(profile: c.profileID))
        guard let json = SpellCheck.containerChange(containerJSON: CraEngineRuntime.preference(SpellCheck.pref, forProfile: path),
                                                    profileIsOn: on) else { return }
        let ok = CraEngineRuntime.setPreference(SpellCheck.pref, json: json, forProfile: path)
        CraLog.note("spell check \(on ? "on" : "off") in \(c.directoryName), as in its profile: \(ok ? "set" : "refused")")
    }
}
