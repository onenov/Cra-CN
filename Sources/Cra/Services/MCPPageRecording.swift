import AppKit
import CraEngine

/// A page's recording or replay (page_recording, #3222): the Network events of a local page go into an MCPRecorder, and a
/// saved recording answers the page's requests (Fetch) and WebSockets (a script before the page's own) instead of its
/// server. The files are private to the user, in mcp-exports, and nothing else can be opened through it.
@MainActor
final class MCPPageRecording {
    private unowned let page: MCPPage
    private var browser: CraBrowser { page.browser }
    private var recorder: MCPRecorder?
    private var started = Date()
    /// The tab went to another address: what was recorded can still be saved.
    private var ended = false
    private var replay: MCPReplay?
    private var script: String?
    private var mainFrame: String?
    /// Counts starts and stops, so an answer that comes after one is thrown away.
    private var turn = 0

    init(_ page: MCPPage) { self.page = page }

    var isReplaying: Bool { replay != nil }
    var isActive: Bool { recorder != nil || replay != nil }
    var owners: Set<UUID> { Set([recorder?.ownerID, replay?.ownerID].compactMap { $0 }) }

    // MARK: The tool

    func run(_ arguments: [String: Any], cdp: MCPCDP, owner: UUID?, mocked: Bool) async throws -> [String: Any] {
        guard !(browser is WebKitBrowser) else {
            throw MCPCDP.Failure(message: "Recording is only available in Cra's Chromium engine.", code: .pageUnavailable)
        }
        if let holder = recorder.map(\.ownerID) ?? replay.map(\.ownerID), holder != owner {
            throw MCPCDP.Failure(message: "Another agent is recording or replaying this tab.", code: .tabBusy)
        }
        switch arguments["action"] as? String ?? "" {
        case "start": return try await start(payloads: arguments["payloads"] as? Bool ?? false, cdp: cdp, owner: owner)
        case "stop": return replay == nil ? try await save(cdp: cdp) : try await stopReplay(cdp: cdp)
        case "events":
            guard let recorder else { throw MCPCDP.Failure(message: "Nothing is being recorded on this tab.", code: .invalidArgument) }
            return try MCPCDP.content(recorder.eventsPayload(since: arguments["sinceId"] as? Int ?? 0))
        case "replay":
            if mocked { throw MCPCDP.Failure(message: "This tab has page_mock rules. Clear them first: a replay answers every request.", code: .invalidArgument) }
            return try await play(arguments["recording"] as? String ?? "", strict: arguments["strict"] as? Bool ?? true, cdp: cdp, owner: owner)
        default: return try MCPCDP.content(status())
        }
    }

    private func status() -> [String: Any] {
        if let replay { return replay.payload(status: "replaying") }
        guard let recorder else { return ["status": "idle"] }
        var out = recorder.finished().summary
        out["status"] = ended ? "ended" : "recording"
        if ended { out["next"] = "The tab went to another address. stop saves what was recorded." }
        return out
    }

    private func localOrigin(_ cdp: MCPCDP) async throws -> LoopbackOrigin {
        let frame = try await cdp.frame()
        guard let url = frame["url"] as? String, let origin = LoopbackOrigin(urlString: url) else {
            throw MCPCDP.Failure(message: MCPRecording.notLocal, code: .invalidArgument)
        }
        mainFrame = frame["id"] as? String
        return origin
    }

    private func start(payloads: Bool, cdp: MCPCDP, owner: UUID?) async throws -> [String: Any] {
        guard !isActive else { throw MCPCDP.Failure(message: "This tab is already recording or replaying. Stop that first.", code: .invalidArgument) }
        let origin = try await localOrigin(cdp)
        turn += 1
        let mine = turn
        recorder = MCPRecorder(origin: origin, payloads: payloads, ownerID: owner)
        started = Date()
        ended = false
        do {
            _ = try await page.enableNetworkCapture(cdp)
            // A page kept in the cache would be recorded as "not changed", without what it said.
            _ = try await cdp.call("Network.setCacheDisabled", ["cacheDisabled": true])
        } catch {
            if turn == mine { clear() }
            throw error
        }
        guard turn == mine else { throw MCPCDP.Failure(message: "The recording was interrupted.") }
        return try MCPCDP.content(["status": "recording", "origin": origin.originString, "payloads": payloads,
                                   "next": "Reload with page_history to record the page from its start, then act, then stop."])
    }

    private func save(cdp: MCPCDP) async throws -> [String: Any] {
        guard recorder != nil else { throw MCPCDP.Failure(message: "Nothing is being recorded or replayed on this tab.", code: .invalidArgument) }
        // Bodies asked for a moment ago are on their way.
        for _ in 0..<20 where recorder?.awaitsBodies == true { try await Task.sleep(for: .milliseconds(50)) }
        guard let recording = recorder?.finished() else { throw MCPCDP.Failure(message: "The recording was interrupted.") }
        let id = MCPRecording.id(at: started, random: UUID())
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let har = try JSONSerialization.data(withJSONObject: recording.har(started: started, version: MCPConnection.serverVersion()), options: options)
        let sockets = try JSONSerialization.data(withJSONObject: recording.timeline(), options: options)
        let harURL = try MCPPage.writePrivateExport(har, filename: MCPRecording.harName(id), label: "the recording")
        let socketsURL = try MCPPage.writePrivateExport(sockets, filename: MCPRecording.socketsName(id), label: "the recording")
        clear()
        var out = recording.summary
        out["status"] = "saved"
        out["recording"] = id
        out["har"] = harURL.path
        out["sockets"] = socketsURL.path
        if let problem = recording.replayProblem { out["replay"] = problem }
        return try MCPCDP.content(out)
    }

    private func play(_ id: String, strict: Bool, cdp: MCPCDP, owner: UUID?) async throws -> [String: Any] {
        guard !isActive else { throw MCPCDP.Failure(message: "This tab is already recording or replaying. Stop that first.", code: .invalidArgument) }
        let origin = try await localOrigin(cdp)
        guard MCPRecording.isID(id), let har = Self.read(MCPRecording.harName(id)), let sockets = Self.read(MCPRecording.socketsName(id)),
              let recording = MCPRecording(har: har, timeline: sockets) else {
            throw MCPCDP.Failure(message: "No recording \(id.prefix(60)) here, or its files were changed into something else.", code: .invalidArgument)
        }
        if let problem = recording.replayProblem { throw MCPCDP.Failure(message: problem, code: .invalidArgument) }
        guard recording.origin == origin.originString else {
            throw MCPCDP.Failure(message: "That recording is of \(recording.origin). Open a page there first.", code: .invalidArgument)
        }
        guard let made = MCPReplay(id: id, recording: recording, strict: strict, ownerID: owner) else { throw MCPCDP.Failure(message: "That recording can't be played.") }
        let source = try made.socketScript()
        turn += 1
        let mine = turn
        replay = made
        do {
            let answer = try await cdp.call(MCPPage.addStartScript, ["source": source], timeout: 10, cleanup: true)
            guard let identifier = answer["identifier"] as? String else { throw MCPCDP.Failure(message: "Chromium didn't take the replay.") }
            guard turn == mine else {
                page.removeStartScript(identifier)
                throw MCPCDP.Failure(message: "The replay was interrupted.")
            }
            script = identifier
            _ = try await cdp.call("Network.setCacheDisabled", ["cacheDisabled": true])
            _ = try await cdp.call("Fetch.enable", ["patterns": [["urlPattern": "*", "requestStage": "Request"]]], timeout: 5)
        } catch {
            if turn == mine { clear() }
            throw error
        }
        guard turn == mine else { throw MCPCDP.Failure(message: "The replay was interrupted.") }
        var out = made.payload(status: "replaying")
        out["next"] = "Reload with page_history to load the page from the recording. stop brings the network back."
        return try MCPCDP.content(out)
    }

    private func stopReplay(cdp: MCPCDP) async throws -> [String: Any] {
        let value = try? await cdp.call("Runtime.evaluate", ["expression": MCPReplay.stopExpression, "returnByValue": true], cleanup: true)
        guard var ending = replay else { throw MCPCDP.Failure(message: "The replay was interrupted.") }
        for mismatch in MCPReplay.socketMismatches((value?["result"] as? [String: Any])?["value"]) { ending.note(mismatch) }
        clear()
        var out = ending.payload(status: "stopped")
        out["next"] = "The network is back. Reload the page to use it."
        return try MCPCDP.content(out)
    }

    /// Ends whatever runs, unsaved, and gives the page its network back.
    func clear() {
        guard isActive else { return }
        turn += 1
        let replayed = replay != nil
        recorder = nil
        replay = nil
        ended = false
        if let script { page.removeStartScript(script) }
        script = nil
        guard !browser.isClosed else { return }
        browser.sendDevToolsMethod("Network.setCacheDisabled", params: #"{"cacheDisabled":false}"#) { _, _ in }
        guard replayed else { return }
        browser.sendDevToolsMethod("Fetch.disable", params: "{}") { _, _ in }
        if let data = try? JSONSerialization.data(withJSONObject: ["expression": MCPReplay.stopExpression]) {
            browser.sendDevToolsMethod("Runtime.evaluate", params: String(decoding: data, as: UTF8.self)) { _, _ in }
        }
    }

    func clear(for owner: UUID) {
        if owners.contains(owner) { clear() }
    }

    // MARK: Events

    func networkEvent(_ method: String, _ object: [String: Any]) {
        guard !ended, recorder != nil, recorder?.event(method, object) == true, let id = object["requestId"] as? String,
              let data = try? JSONSerialization.data(withJSONObject: ["requestId": id]) else { return }
        let mine = turn
        browser.sendDevToolsMethod("Network.getResponseBody", params: String(decoding: data, as: UTF8.self)) { [weak self] value, _ in
            Task { @MainActor [weak self] in
                guard let self, self.turn == mine else { return }
                let answer = value.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
                self.recorder?.body(for: id, answer?["body"] as? String, base64: answer?["base64Encoded"] as? Bool ?? false)
            }
        }
    }

    /// The tab's main document changed.
    func navigated(to url: String, unreachableURL: String?) {
        let address = unreachableURL ?? url
        if let recorder, LoopbackOrigin(urlString: recorder.recording.origin)?.isSameOrigin(as: address) != true { ended = true }
        if let replay, LoopbackOrigin(urlString: replay.recording.origin)?.isSameOrigin(as: address) != true { clear() }
    }

    /// Answers a paused request from the recording. False when no replay runs.
    func requestPaused(_ object: [String: Any]) -> Bool {
        guard replay != nil, let id = object["requestId"] as? String else { return false }
        let request = object["request"] as? [String: Any] ?? [:]
        let mainDocument = object["resourceType"] as? String == "Document" && (mainFrame == nil || object["frameId"] as? String == mainFrame)
        let answer = page.allowsScriptsProvider()
            ? replay?.answer(method: request["method"] as? String ?? "GET", url: request["url"] as? String ?? "", body: request["postData"] as? String, mainDocument: mainDocument) ?? .pass
            : .pass
        switch answer {
        case .pass: page.resolveRequest("Fetch.continueRequest", ["requestId": id])
        case .fail(let reason): page.resolveRequest("Fetch.failRequest", ["requestId": id, "errorReason": reason])
        case .fulfill(var params):
            params["requestId"] = id
            page.resolveRequest("Fetch.fulfillRequest", params)
        }
        return true
    }

    // MARK: Files

    private static let readLimit = 134_217_728

    /// A recording's file: a plain file of the user's in mcp-exports, never through a link.
    private static func read(_ name: String) -> [String: Any]? {
        let fd = open(AppPaths.file("mcp-exports").appendingPathComponent(name).path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == getuid(), info.st_size <= readLimit,
              let data = try? handle.readToEnd() else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
