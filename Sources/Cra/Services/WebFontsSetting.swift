import CraCore
import CraEngine
import Foundation

/// chrome://settings/fonts, one set for a profile and its tab containers (GitHub #3311, CraCore WebFonts): a container takes
/// its profile's fonts and sizes, and an edit on the page while it is open in a container reaches the profile and the others.
@MainActor
enum WebFontsSetting {
    private static var listening = false
    /// By container folder, both sides after the last pass, so an edit is told from what Cra wrote.
    private static var seen: [String: WebFonts.Seen] = [:]
    /// Edits for a profile that is loading (Default under ""): written once it has, and its choice until then.
    private static var waiting: [String: WebFonts.Values] = [:]

    /// A folder's fonts and sizes now: Chromium's, or the file's while it hasn't loaded. nil path is Default.
    static func values(path: String?) -> WebFonts.Values {
        guard CraEngineRuntime.loadState(ofProfile: path) == 2 else {
            let saved = (try? Data(contentsOf: preferencesFile(path))).map(WebFonts.values(preferencesFile:)) ?? [:]
            return saved.merging(waiting[path ?? ""] ?? [:]) { $1 }
        }
        var found: WebFonts.Values = [:]
        for pref in WebFonts.prefs { found[pref] = CraEngineRuntime.preference(pref, forProfile: path).flatMap(WebFonts.normalized) }
        return found
    }

    /// Run at launch, as a folder loads, when the page says a font changed and on each minute's pass.
    static func apply(store: SidebarStore) {
        if !listening {
            listening = true
            ProfileLoads.add { [weak store] path in
                if let edits = waiting.removeValue(forKey: path) { write(edits, path: path) }
                if let store { apply(store: store) }
            }
        }
        // An edit found in one container has to reach those already passed: once more, and there is nothing left to take in.
        if pass(store: store) { _ = pass(store: store) }
    }

    /// Whether a profile took an edit from one of its containers.
    private static func pass(store: SidebarStore) -> Bool {
        var took = false
        for c in store.tabContainers {
            let path = store.containerPath(c), home = store.profilePath(profile: c.profileID)
            guard CraEngineRuntime.loadState(ofProfile: path) == 2 else { continue }
            let changes = WebFonts.changes(profile: values(path: home), container: values(path: path), last: seen[path])
            if !changes.isEmpty {
                write(changes.container, path: path)
                for pref in changes.containerResets { CraEngineRuntime.resetPreference(pref, forProfile: path) }
                if !changes.profile.isEmpty {
                    took = true
                    switch CraEngineRuntime.loadState(ofProfile: home) {
                    case 2: write(changes.profile, path: home)
                    case 0 where writeFile(changes.profile, path: home): break
                    default: waiting[home ?? "", default: [:]].merge(changes.profile) { $1 }
                    }
                }
                let given = changes.container.count + changes.containerResets.count
                CraLog.note("web fonts: \(c.directoryName) took \(given), gave its profile \(changes.profile.count)")
            }
            seen[path] = WebFonts.Seen(profile: values(path: home), container: values(path: path))
        }
        return took
    }

    private static func preferencesFile(_ path: String?) -> URL {
        (path.map { URL(fileURLWithPath: $0) } ?? AppPaths.chromiumCache.appendingPathComponent("Default")).appendingPathComponent("Preferences")
    }

    /// For a profile no one has asked for this session: nothing in Cra has its file open, and Chromium reads it when the
    /// profile loads. Written whole, so a load never reads half a file.
    private static func writeFile(_ values: WebFonts.Values, path: String?) -> Bool {
        let file = preferencesFile(path)
        guard let data = try? Data(contentsOf: file), let changed = WebFonts.writing(values, toPreferencesFile: data) else { return false }
        return (try? changed.write(to: file, options: .atomic)) != nil
    }

    private static func write(_ values: WebFonts.Values, path: String?) {
        for (pref, json) in values where !CraEngineRuntime.setPreference(pref, json: json, forProfile: path) {
            CraLog.note("web fonts: Chromium refused \(pref)")
        }
    }

    /// Chromium's settings page is open: once a font or size changes on it, everything follows without waiting for the
    /// minute's pass. Answers once per change, a moment after the last one (the size is a slider), then listens again.
    static func watch(_ browser: CraBrowser, store: SidebarStore) {
        guard !browser.isIncognito else { return }
        let js = """
        (() => {
          const prefs = typeof chrome === 'undefined' ? null : chrome.settingsPrivate?.onPrefsChanged;
          if (!prefs) return null;
          return window.__craWebFonts ??= new Promise(resolve => {
            let soon;
            const heard = changed => {
              if (!changed.some(p => p.key.startsWith('webkit.webprefs.'))) return;
              clearTimeout(soon);
              soon = setTimeout(() => { prefs.removeListener(heard); window.__craWebFonts = null; resolve('changed'); }, 200);
            };
            prefs.addListener(heard);
          });
        })()
        """
        guard let data = try? JSONSerialization.data(withJSONObject: ["expression": js, "returnByValue": true, "awaitPromise": true]),
              let params = String(data: data, encoding: .utf8) else { return }
        browser.sendDevToolsMethod("Runtime.evaluate", params: params, completion: BrowserManager.replyOnMain { [weak browser, weak store] result, _ in
            guard let browser, let store, BrowserManager.stringResult(result) == "changed" else { return }
            apply(store: store)
            if browser.currentURL.hasPrefix("chrome://settings") { watch(browser, store: store) }
        })
    }
}
