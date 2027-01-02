import CraCore
import Foundation
import Testing

/// page_recording: what a local page got from its server, and the answers it gets back without it (#3222).
struct MCPRecordingTests {
    private static let page = "http://127.0.0.1:4000"
    private static let id = "recording-20261231-151200-1a2b3c4d"

    private struct Tape {
        var recorder: MCPRecorder
        init(payloads: Bool) { recorder = MCPRecorder(origin: LoopbackOrigin(urlString: page)!, payloads: payloads, ownerID: nil) }

        mutating func send(_ method: String, _ params: [String: Any], at time: Double) -> Bool {
            recorder.event("Network." + method, params.merging(["timestamp": time]) { $1 })
        }

        /// One finished request, its body included when the recorder asks for it.
        mutating func request(_ id: String, _ path: String, method: String = "GET", type: String = "Fetch", mime: String = "application/json",
                              status: Int = 200, sent: String? = nil, body: String?, at time: Double) {
            var request: [String: Any] = ["url": path.hasPrefix("http") ? path : page + path, "method": method, "headers": ["Content-Type": "application/json", "Cookie": "sid=abc"]]
            request["postData"] = sent
            _ = send("requestWillBeSent", ["requestId": id, "type": type, "request": request], at: time)
            _ = send("responseReceived", ["requestId": id, "response": ["status": status, "mimeType": mime, "headers": ["Content-Type": mime, "Set-Cookie": "sid=abc", "Content-Length": "9"]]], at: time)
            if send("loadingFinished", ["requestId": id], at: time + 0.05) { recorder.body(for: id, body, base64: false) }
        }

        mutating func socket(_ id: String, _ messages: [(sent: Bool, text: String)], at time: Double) {
            _ = send("webSocketCreated", ["requestId": id, "url": "ws://127.0.0.1:4001/live"], at: time)
            _ = send("webSocketHandshakeResponseReceived", ["requestId": id], at: time)
            for (n, message) in messages.enumerated() {
                _ = send(message.sent ? "webSocketFrameSent" : "webSocketFrameReceived",
                         ["requestId": id, "response": ["opcode": 1, "payloadData": message.text]], at: time + Double(n + 1) / 10)
            }
            _ = send("webSocketClosed", ["requestId": id], at: time + 1)
        }
    }

    private static func dashboard(payloads: Bool = true) -> MCPRecording {
        var tape = Tape(payloads: payloads)
        tape.request("1", "/", type: "Document", mime: "text/html", body: "<h1>Items</h1>", at: 10)
        tape.request("2", "/items", body: "[]", at: 10.1)
        tape.socket("3", [(true, "{\"join\":1}"), (false, "{\"item\":\"one\"}")], at: 10.2)
        return tape.recorder.finished()
    }

    private static func body(_ answer: MCPReplay.Answer) -> String? {
        guard case .fulfill(let params) = answer, let body = params["body"] as? String else { return nil }
        return Data(base64Encoded: body).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func fails(_ answer: MCPReplay.Answer) -> String? { if case .fail(let reason) = answer { return reason }; return nil }
    private static func passes(_ answer: MCPReplay.Answer) -> Bool { if case .pass = answer { return true }; return false }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func aRecordingHoldsNoPayloadsUnlessAsked() {
        let plain = Self.dashboard(payloads: false)
        #expect(plain.exchanges.map(\.url) == [Self.page + "/", Self.page + "/items"] && plain.exchanges.map(\.status) == [200, 200])
        #expect(plain.exchanges.allSatisfy { $0.body == nil && $0.bodySkipped == "metadata only" })
        #expect(plain.sockets.first?.events.map(\.kind) == [.open, .sent, .received, .close])
        #expect(plain.sockets.first?.events.allSatisfy { $0.text == nil } == true)
        #expect(plain.sockets.first?.events.map(\.atMs) == [200, 300, 400, 1200])
        #expect(plain.replayProblem?.contains("payloads=true") == true)
        #expect(Self.dashboard().replayProblem == nil)
        #expect(MCPRecording(origin: Self.page, payloads: true).replayProblem?.contains("empty") == true)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func secretsAreTakenOutBeforeAnythingIsKept() throws {
        var tape = Tape(payloads: true)
        tape.request("1", "/login?token=hunter2hunter2", method: "POST", sent: "{\"password\":\"hunter2\"}", body: "{\"access_token\":\"hunter2\",\"name\":\"Ana\"}", at: 1)
        tape.socket("2", [(false, "{\"password\":\"hunter2\"}")], at: 2)
        let recording = tape.recorder.finished()
        let files = try [recording.har(started: Date(timeIntervalSince1970: 0), version: "1"), recording.timeline()]
            .map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }.joined()
        #expect(!files.contains("hunter2") && !files.contains("sid=abc"))
        #expect(files.contains("Ana"))
        let told = String(decoding: try JSONSerialization.data(withJSONObject: tape.recorder.eventsPayload(since: 0)), as: UTF8.self)
        #expect(!told.contains("hunter2"))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func onlyThePagesOwnAddressAndLocalSocketsAreRecorded() {
        var tape = Tape(payloads: true)
        tape.request("1", "https://example.com/font.woff", body: "x", at: 1)
        tape.request("2", "http://127.0.0.1:4100/api", body: "x", at: 1)
        _ = tape.send("webSocketCreated", ["requestId": "3", "url": "wss://example.com/live"], at: 1)
        _ = tape.send("webSocketFrameReceived", ["requestId": "9", "response": ["opcode": 1, "payloadData": "early"]], at: 1)
        let recording = tape.recorder.finished()
        #expect(recording.exchanges.isEmpty && recording.sockets.isEmpty)
        #expect(recording.dropped == ["other_address": 3, "opened_before_recording": 1])
        #expect(MCPRecording.isLocalSocket("ws://localhost:1/x") && MCPRecording.isLocalSocket("wss://[::1]/x"))
        #expect(MCPRecording.socketURL("ws://127.0.0.1:4001/live") == "ws://127.0.0.1:4001/live")
        #expect(MCPRecording.socketURL("wss://localhost/live?token=hunter2hunter2").hasPrefix("wss://localhost/live?token="))
        #expect(!MCPRecording.socketURL("wss://localhost/live?token=hunter2hunter2").contains("hunter2"))
        #expect(!MCPRecording.isLocalSocket("ws://localhost.example.com/") && !MCPRecording.isLocalSocket("http://localhost/"))
    }

    @Test func aRecordingStaysWithinItsLimitsAndSaysWhatItLeftOut() {
        var tape = Tape(payloads: true)
        for n in 0..<(MCPRecording.maxExchanges + 3) { tape.request("r\(n)", "/\(n)", body: "1", at: 1) }
        tape.request("late", "/late", body: "1", at: 2)
        #expect(tape.recorder.recording.exchanges.count == MCPRecording.maxExchanges)
        #expect(tape.recorder.recording.dropped["too_many_requests"] == 4)

        var big = Tape(payloads: true)
        big.request("1", "/big", mime: "text/plain", body: String(repeating: "a", count: MCPRecording.maxBodyBytes + 1), at: 1)
        #expect(big.recorder.recording.exchanges[0].body == nil && big.recorder.recording.exchanges[0].bodySkipped == "too_large")
        #expect(big.recorder.recording.dropped == ["too_large": 1])

        var chatty = Tape(payloads: true)
        chatty.socket("1", Array(repeating: (sent: false, text: "x"), count: MCPRecording.maxSocketEvents + 5), at: 1)
        #expect(chatty.recorder.recording.sockets[0].events.count == MCPRecording.maxSocketEvents)
        #expect(chatty.recorder.recording.dropped["too_many_frames"] == 7)
    }

    @Test func eventsAreReadWithACursorThatTellsWhatWasMissed() {
        var tape = Tape(payloads: false)
        tape.request("1", "/items", body: nil, at: 1)
        tape.socket("2", [(false, "hello")], at: 2)
        let all = tape.recorder.events(since: 0)
        #expect(all.events.map(\.kind) == ["http", "socket_open", "socket_received", "socket_close"] && all.dropped == 0 && !all.hasMore)
        #expect(all.events[2].detail == "5 bytes" && all.events[2].text == nil)
        #expect(tape.recorder.events(since: all.events[2].id).events.map(\.kind) == ["socket_close"])
        #expect(tape.recorder.events(since: all.events[3].id).events.isEmpty)
        tape.socket("3", Array(repeating: (sent: false, text: "x"), count: MCPRecorder.eventLimit), at: 3)
        let later = tape.recorder.events(since: 4)
        #expect(later.events.count == MCPRecorder.eventPage && later.hasMore)
        #expect(later.dropped == (later.events.first?.id ?? 0) - 5 && later.dropped > 0)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func theFilesReadBackAsTheSameRecording() throws {
        let recording = Self.dashboard()
        func again(_ value: [String: Any]) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: value)) as? [String: Any])
        }
        let har = try again(recording.har(started: Date(timeIntervalSince1970: 1_800_000_000), version: "1.0.9"))
        let log = try #require(har["log"] as? [String: Any])
        #expect(log["version"] as? String == "1.2" && (log["entries"] as? [[String: Any]])?.count == 2)
        #expect(MCPRecording(har: har, timeline: try again(recording.timeline())) == recording)
        #expect(MCPRecording(har: [:], timeline: [:]) == nil)
        var other = log
        other["_origin"] = "https://example.com"
        #expect(MCPRecording(har: ["log": other], timeline: [:]) == nil)
        #expect(MCPRecording(har: har, timeline: ["sockets": [["url": "wss://example.com/x"]]]) == nil)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func aStrictReplayAnswersWhatWasRecordedAndFailsTheRest() throws {
        var replay = try #require(MCPReplay(id: Self.id, recording: Self.dashboard(), strict: true, ownerID: nil))
        let main = replay.answer(method: "GET", url: Self.page + "/", body: nil, mainDocument: true)
        #expect(Self.body(main) == "<h1>Items</h1>")
        guard case .fulfill(let params) = main, let headers = params["responseHeaders"] as? [[String: String]] else { Issue.record("no answer"); return }
        #expect(headers == [["name": "cache-control", "value": "no-store"], ["name": "content-type", "value": "text/html"]])
        #expect(Self.body(replay.answer(method: "GET", url: Self.page + "/items", body: nil, mainDocument: false)) == "[]")
        #expect(Self.fails(replay.answer(method: "GET", url: Self.page + "/other", body: nil, mainDocument: false)) == "BlockedByClient")
        #expect(Self.fails(replay.answer(method: "POST", url: Self.page + "/items", body: "1", mainDocument: false)) == "BlockedByClient")
        #expect(Self.fails(replay.answer(method: "GET", url: "https://example.com/font.woff", body: nil, mainDocument: false)) == "BlockedByClient")
        #expect(Self.passes(replay.answer(method: "GET", url: "https://example.com/", body: nil, mainDocument: true)))
        #expect(replay.answered == 2 && replay.mismatches.map(\.what) == Array(repeating: "not_recorded", count: 3))
        #expect((replay.payload(status: "replaying")["mismatches"] as? [[String: Any]])?.count == 3)
    }

    @Test func aReplayThatIsNotStrictLetsTheRestThroughAndStillReportsIt() throws {
        var replay = try #require(MCPReplay(id: Self.id, recording: Self.dashboard(), strict: false, ownerID: nil))
        #expect(Self.passes(replay.answer(method: "GET", url: Self.page + "/other", body: nil, mainDocument: false)))
        #expect(replay.mismatches == [.init(what: "not_recorded", method: "GET", url: Self.page + "/other")])
        for _ in 0..<(MCPReplay.mismatchLimit + 4) { _ = replay.answer(method: "GET", url: Self.page + "/other", body: nil, mainDocument: false) }
        #expect(replay.mismatches.count == MCPReplay.mismatchLimit && replay.moreMismatches == 5)
        #expect(MCPReplay(id: Self.id, recording: Self.dashboard(payloads: false), strict: true, ownerID: nil) == nil)
    }

    @Test func theSameRequestAgainGetsTheNextAnswerAndThenTheLastOne() throws {
        var tape = Tape(payloads: true)
        for (n, body) in ["[]", "[1]"].enumerated() { tape.request("g\(n)", "/items", body: body, at: Double(n)) }
        tape.request("a", "/add", method: "POST", sent: "{\"n\":1}", body: "one", at: 3)
        tape.request("b", "/add", method: "POST", sent: "{\"n\":2}", body: "two", at: 4)
        _ = tape.send("requestWillBeSent", ["requestId": "x", "request": ["url": Self.page + "/down", "method": "GET"]], at: 5)
        _ = tape.send("loadingFailed", ["requestId": "x", "errorText": "net::ERR_CONNECTION_REFUSED"], at: 5)
        var replay = try #require(MCPReplay(id: Self.id, recording: tape.recorder.finished(), strict: true, ownerID: nil))
        let polls = (0..<3).map { _ in Self.body(replay.answer(method: "GET", url: Self.page + "/items", body: nil, mainDocument: false)) }
        #expect(polls == ["[]", "[1]", "[1]"])
        #expect(Self.body(replay.answer(method: "POST", url: Self.page + "/add", body: "{\"n\":2}", mainDocument: false)) == "two")
        #expect(Self.fails(replay.answer(method: "GET", url: Self.page + "/down", body: nil, mainDocument: false)) == "Failed")
        #expect(replay.mismatches.isEmpty)
    }

    @Test func aRedirectAndAnEventStreamPlayBack() throws {
        var tape = Tape(payloads: true)
        _ = tape.send("requestWillBeSent", ["requestId": "1", "request": ["url": Self.page + "/old", "method": "GET"]], at: 1)
        _ = tape.send("requestWillBeSent", ["requestId": "1", "request": ["url": Self.page + "/new", "method": "GET"],
                                            "redirectResponse": ["status": 302, "headers": ["Location": "/new"]]], at: 1.1)
        _ = tape.send("responseReceived", ["requestId": "1", "response": ["status": 200, "mimeType": "text/event-stream", "headers": [String: Any]()]], at: 1.2)
        for text in ["one", "two"] { _ = tape.send("eventSourceMessageReceived", ["requestId": "1", "eventName": "message", "eventId": "", "data": text], at: 1.3) }
        #expect(!tape.recorder.awaitsBodies)
        let recording = tape.recorder.finished()
        #expect(recording.dropped.isEmpty && recording.exchanges.map(\.status) == [302, 200])
        #expect(recording.exchanges[1].body == "retry: 86400000\n\ndata: one\n\ndata: two\n\n")
        var replay = try #require(MCPReplay(id: Self.id, recording: recording, strict: true, ownerID: nil))
        #expect(Self.body(replay.answer(method: "GET", url: Self.page + "/new", body: nil, mainDocument: false))?.contains("data: two") == true)
    }

    @Test func aSocketTapeCantLeaveItsScript() throws {
        var tape = Tape(payloads: true)
        tape.socket("1", [(false, "</script>\"); alert(1); (\"")], at: 1)
        let script = try #require(MCPReplay(id: Self.id, recording: tape.recorder.finished(), strict: true, ownerID: nil)).socketScript()
        #expect(script.hasPrefix("if (globalThis.location.origin === \"\(Self.page)\")"))
        #expect(script.contains("\\\"); alert(1); (\\\""))
        let told: [[String: Any]] = [["what": "socket", "url": "ws://127.0.0.1:4001/new"], ["what": "nonsense", "url": "x"], ["what": "extra_message"]]
        #expect(MCPReplay.socketMismatches(told) == [.init(what: "socket", url: "ws://127.0.0.1:4001/new")])
        #expect(MCPReplay.socketMismatches("no") == [])
    }

    @Test func idsNameNothingButARecording() {
        let made = MCPRecording.id(at: Date(timeIntervalSince1970: 1_800_000_000), random: UUID())
        #expect(MCPRecording.isID(made) && made.count == MCPRecording.idLength)
        for bad in ["", "../settings", Self.id + "/..", Self.id + "\n", "recording-1", Self.id.uppercased()] { #expect(!MCPRecording.isID(bad), "\(bad)") }
        #expect(MCPRecording.harName(Self.id) == Self.id + ".har" && MCPRecording.socketsName(Self.id) == Self.id + ".sockets.json")
    }

    @Test(arguments: [
        (["action": "start"], true), (["action": "start", "payloads": true], true), (["action": "stop"], true), (["action": "status"], true),
        (["action": "events", "sinceId": 4], true), (["action": "replay", "recording": id], true), (["action": "replay", "recording": id, "strict": false], true),
        (["action": "play"], false), (["action": "replay"], false), (["action": "replay", "recording": "../../settings.json"], false),
        (["action": "stop", "payloads": true], false), (["action": "start", "strict": true], false), (["action": "start", "sinceId": 1], false),
    ] as [([String: any Sendable], Bool)])
    func callsAreChecked(call: [String: any Sendable], fine: Bool) {
        #expect(MCPProtocol.validate(name: "page_recording", arguments: call.merging(["tabId": "t"]) { $1 }) == fine)
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/3222"))
    func itFollowsTheJavaScriptSwitch() {
        var settings = MCPSettings()
        settings.allowsScripts = false
        #expect(settings.disabledTools.contains("page_recording"))
        settings.allowsScripts = true
        #expect(!settings.disabledTools.contains("page_recording"))
        #expect(MCPSettings.setting(forDisabledTool: "page_recording") == "allowsScripts" && !MCPProtocol.readTools.contains("page_recording"))
    }
}
