import Foundation

/// What a local page got from its server, kept to play back without it (page_recording, #3222): the requests to the
/// tab's own address, and its WebSockets. Everything in it went through the same redaction as page_network.
public struct MCPRecording: Equatable, Sendable {
    public static let maxExchanges = 500
    public static let maxSocketEvents = 2_000
    public static let maxBodyBytes = 1_048_576
    public static let maxTotalBytes = 16_777_216

    public struct Exchange: Equatable, Sendable {
        public var startedMs = 0
        public var durationMs: Int?
        public var method = "GET"
        public var url = ""
        public var type = "Other"
        public var requestHeaders: [String: String] = [:]
        public var requestBody: String?
        /// 0 until a response came; stays 0 for a request that failed.
        public var status = 0
        public var responseHeaders: [String: String] = [:]
        public var mimeType = ""
        public var body: String?
        public var bodyIsBase64 = false
        /// Why the recording has no body: metadata only, too_large, unavailable, binary, streaming.
        public var bodySkipped: String?
        public var error: String?
        public init() {}
    }

    public struct SocketEvent: Equatable, Sendable {
        public enum Kind: String, Sendable { case open, sent, received, close, error }
        public var atMs: Int
        public var kind: Kind
        public var bytes: Int
        public var text: String?
        public init(atMs: Int, kind: Kind, bytes: Int = 0, text: String? = nil) {
            self.atMs = atMs; self.kind = kind; self.bytes = bytes; self.text = text
        }
    }

    public struct Socket: Equatable, Sendable {
        public var url: String
        public var openedMs: Int
        public var events: [SocketEvent]
        public init(url: String, openedMs: Int, events: [SocketEvent]) { self.url = url; self.openedMs = openedMs; self.events = events }
    }

    public var origin: String
    public var payloads: Bool
    public var exchanges: [Exchange] = []
    public var sockets: [Socket] = []
    /// What isn't in the recording, by reason.
    public var dropped: [String: Int] = [:]

    public init(origin: String, payloads: Bool) { self.origin = origin; self.payloads = payloads }

    /// Why this recording can't be played back, or nil.
    public var replayProblem: String? {
        if !payloads { return "This recording holds no payloads, so there is nothing to answer with. Record again with payloads=true." }
        if exchanges.isEmpty && sockets.isEmpty { return "This recording is empty. Start it, reload the page, then stop." }
        return nil
    }

    /// The counts an agent is told.
    public var summary: [String: Any] {
        ["origin": origin, "payloads": payloads, "requests": exchanges.count, "webSockets": sockets.count,
         "messages": sockets.reduce(0) { $0 + $1.events.filter { $0.kind == .sent || $0.kind == .received }.count }, "dropped": dropped]
    }

    // MARK: Files

    /// HAR 1.2, for the HTTP part. Names starting with _ are Cra's own, as the format allows.
    public func har(started: Date, version: String) -> [String: Any] {
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func headers(_ all: [String: String]) -> [[String: Any]] { all.sorted { $0.key < $1.key }.map { ["name": $0.key, "value": $0.value] } }
        let entries = exchanges.map { exchange -> [String: Any] in
            var request: [String: Any] = ["method": exchange.method, "url": exchange.url, "httpVersion": "", "cookies": [], "queryString": Self.query(exchange.url),
                                          "headers": headers(exchange.requestHeaders), "headersSize": -1, "bodySize": exchange.requestBody?.utf8.count ?? -1]
            if let body = exchange.requestBody { request["postData"] = ["mimeType": exchange.requestHeaders["content-type"] ?? "", "text": body] as [String: Any] }
            var content: [String: Any] = ["size": exchange.body?.utf8.count ?? 0, "mimeType": exchange.mimeType]
            if let body = exchange.body { content["text"] = body }
            if exchange.bodyIsBase64 { content["encoding"] = "base64" }
            if let skipped = exchange.bodySkipped { content["comment"] = skipped }
            var entry: [String: Any] = [
                "startedDateTime": clock.string(from: started.addingTimeInterval(Double(exchange.startedMs) / 1000)),
                "time": exchange.durationMs ?? 0, "request": request, "cache": [String: Any](),
                "response": ["status": exchange.status, "statusText": "", "httpVersion": "", "cookies": [], "headers": headers(exchange.responseHeaders),
                             "content": content, "redirectURL": exchange.responseHeaders["location"] ?? "", "headersSize": -1, "bodySize": -1] as [String: Any],
                "timings": ["send": 0, "wait": exchange.durationMs ?? 0, "receive": 0],
                "_startedMs": exchange.startedMs, "_resourceType": exchange.type,
            ]
            if let error = exchange.error { entry["_error"] = error }
            return entry
        }
        return ["log": ["version": "1.2", "creator": ["name": "Cra", "version": version], "entries": entries,
                        "_origin": origin, "_payloads": payloads, "_dropped": dropped] as [String: Any]]
    }

    private static func query(_ url: String) -> [[String: Any]] {
        (URLComponents(string: url)?.queryItems ?? []).map { ["name": $0.name, "value": $0.value ?? ""] }
    }

    /// The WebSockets, which HAR has no place for.
    public func timeline() -> [String: Any] {
        ["version": 1, "origin": origin, "sockets": sockets.map { socket -> [String: Any] in
            ["url": socket.url, "openedMs": socket.openedMs, "events": socket.events.map { event -> [String: Any] in
                var out: [String: Any] = ["atMs": event.atMs, "kind": event.kind.rawValue, "bytes": event.bytes]
                if let text = event.text { out["text"] = text }
                return out
            }]
        }]
    }

    /// Reads the two files `har` and `timeline` wrote; nil when they aren't a recording of a local page.
    public init?(har: [String: Any], timeline: [String: Any]) {
        guard let log = har["log"] as? [String: Any], let origin = log["_origin"] as? String,
              let local = LoopbackOrigin(urlString: origin), let entries = log["entries"] as? [[String: Any]], entries.count <= Self.maxExchanges else { return nil }
        self.init(origin: local.originString, payloads: log["_payloads"] as? Bool ?? false)
        dropped = log["_dropped"] as? [String: Int] ?? [:]
        func headers(_ value: Any?) -> [String: String] {
            Dictionary((value as? [[String: Any]] ?? []).compactMap { row in (row["name"] as? String).flatMap { name in (row["value"] as? String).map { (name.lowercased(), $0) } } },
                       uniquingKeysWith: { first, _ in first })
        }
        for entry in entries {
            guard let request = entry["request"] as? [String: Any], let response = entry["response"] as? [String: Any],
                  let url = request["url"] as? String, local.isSameOrigin(as: url) else { return nil }
            let content = response["content"] as? [String: Any] ?? [:]
            var exchange = Exchange()
            exchange.startedMs = entry["_startedMs"] as? Int ?? 0
            exchange.durationMs = entry["time"] as? Int
            exchange.method = request["method"] as? String ?? "GET"
            exchange.url = url
            exchange.type = entry["_resourceType"] as? String ?? "Other"
            exchange.requestHeaders = headers(request["headers"])
            exchange.requestBody = (request["postData"] as? [String: Any])?["text"] as? String
            exchange.status = response["status"] as? Int ?? 0
            exchange.responseHeaders = headers(response["headers"])
            exchange.mimeType = content["mimeType"] as? String ?? ""
            exchange.body = content["text"] as? String
            exchange.bodyIsBase64 = content["encoding"] as? String == "base64"
            exchange.bodySkipped = content["comment"] as? String
            exchange.error = entry["_error"] as? String
            exchanges.append(exchange)
        }
        for socket in timeline["sockets"] as? [[String: Any]] ?? [] {
            guard let url = socket["url"] as? String, Self.isLocalSocket(url) else { return nil }
            let events = (socket["events"] as? [[String: Any]] ?? []).compactMap { event -> SocketEvent? in
                guard let kind = (event["kind"] as? String).flatMap(SocketEvent.Kind.init(rawValue:)) else { return nil }
                return SocketEvent(atMs: event["atMs"] as? Int ?? 0, kind: kind, bytes: event["bytes"] as? Int ?? 0, text: event["text"] as? String)
            }
            sockets.append(Socket(url: url, openedMs: socket["openedMs"] as? Int ?? 0, events: events))
        }
    }

    /// A WebSocket address on this Mac, at any port: a page's sockets often have a server of their own.
    public static func isLocalSocket(_ url: String) -> Bool {
        let lower = url.lowercased()
        guard lower.hasPrefix("ws://") || lower.hasPrefix("wss://") else { return false }
        return LoopbackOrigin(urlString: "http" + url.dropFirst(2)) != nil
    }

    /// A WebSocket's address with its secrets out. MCPRedaction knows web addresses only, and gives nothing but "ws:…".
    public static func socketURL(_ url: String) -> String {
        guard url.lowercased().hasPrefix("ws") else { return MCPRedaction.url(url) }
        return "ws" + MCPRedaction.url("http" + url.dropFirst(2)).dropFirst(4)
    }

    // MARK: Names

    /// `recording-20261231-151200-1a2b3c4d`: the only names page_recording replay takes, so it opens nothing else.
    public static func id(at date: Date, random: UUID) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        return "recording-\(format.string(from: date))-\(random.uuidString.prefix(8).lowercased())"
    }

    public static func isID(_ text: String) -> Bool {
        text.range(of: "^recording-[0-9]{8}-[0-9]{6}-[0-9a-f]{8}$", options: .regularExpression) != nil && !text.contains("\n")
    }
    public static func harName(_ id: String) -> String { id + ".har" }
    public static func socketsName(_ id: String) -> String { id + ".sockets.json" }

    // MARK: Arguments

    public static let idLength = 34
    public static let actions = ["start", "stop", "status", "events", "replay"]
    public static let disabledReason = "page_recording is off. The user can turn on Settings ▸ AI ▸ Agents ▸ Let agents run JavaScript in pages."
    public static let notLocal = "page_recording works on local pages only (http or https on localhost, 127.0.0.1 or [::1])."

    /// Why a `page_recording` call's arguments are refused, or nil when they are valid.
    public static func problem(arguments: [String: Any]) -> String? {
        let action = arguments["action"] as? String ?? ""
        guard actions.contains(action) else { return "action must be one of " + actions.joined(separator: ", ") + "." }
        for (key, its) in [("payloads", "start"), ("sinceId", "events"), ("recording", "replay"), ("strict", "replay")] where arguments[key] != nil && action != its {
            return "\(key) goes with action \(its)."
        }
        if action == "replay" {
            guard let id = arguments["recording"] as? String else { return "page_recording replay needs recording, the id stop gave." }
            if !isID(id) { return "recording must be an id page_recording stop gave." }
        }
        return nil
    }
}

/// Builds an MCPRecording from Chromium's Network events.
public struct MCPRecorder: Sendable {
    public private(set) var recording: MCPRecording
    public let ownerID: UUID?
    private let origin: LoopbackOrigin
    private var startStamp: Double?
    /// The exchange or socket a request ID stands for. A redirect moves its ID on to the next exchange.
    private var pending: [String: Int] = [:]
    private var sockets: [String: Int] = [:]
    private var streams: [String: String] = [:]
    private var socketEvents = 0
    private var bytes = 0

    /// One thing that happened, for page_recording events. Never a payload unless payloads were asked for.
    public struct Event: Equatable, Sendable {
        public let id: Int
        public let kind: String
        public let url: String
        public let detail: String
        public let text: String?
    }
    public static let eventLimit = 1_000
    public static let eventPage = 100
    public private(set) var events: [Event] = []
    private var lastEvent = 0

    public init(origin: LoopbackOrigin, payloads: Bool, ownerID: UUID?) {
        self.origin = origin
        self.ownerID = ownerID
        recording = MCPRecording(origin: origin.originString, payloads: payloads)
    }

    private mutating func drop(_ reason: String) { recording.dropped[reason, default: 0] += 1 }

    private mutating func note(_ kind: String, _ url: String, _ detail: String = "", text: String? = nil) {
        lastEvent += 1
        events.append(Event(id: lastEvent, kind: kind, url: url, detail: detail, text: text.map { String($0.prefix(2_000)) }))
        if events.count > Self.eventLimit { events.removeFirst(events.count - Self.eventLimit) }
    }

    /// The events after `id`, oldest first, and how many fell out of the buffer before they were read.
    public func events(since id: Int) -> (events: [Event], dropped: Int, hasMore: Bool) {
        let first = events.first?.id ?? lastEvent + 1
        let rest = events.filter { $0.id > id }
        return (Array(rest.prefix(Self.eventPage)), max(0, first - 1 - max(0, id)), rest.count > Self.eventPage)
    }

    private mutating func ms(_ params: [String: Any]) -> Int {
        guard let stamp = (params["timestamp"] as? NSNumber)?.doubleValue else { return 0 }
        let start = startStamp ?? stamp
        startStamp = start
        return max(0, Int(((stamp - start) * 1000).rounded()))
    }

    /// Takes one Network event. True when the caller should fetch this request's response body now, before the page moves on.
    public mutating func event(_ method: String, _ params: [String: Any]) -> Bool {
        guard let id = params["requestId"] as? String else { return false }
        let now = ms(params)
        switch method {
        case "Network.requestWillBeSent":
            let request = params["request"] as? [String: Any] ?? [:]
            if let redirect = params["redirectResponse"] as? [String: Any], let index = pending.removeValue(forKey: id) {
                respond(index, redirect)
                recording.exchanges[index].durationMs = now - recording.exchanges[index].startedMs
                note("http", recording.exchanges[index].url, "\(recording.exchanges[index].status)")
            }
            let url = request["url"] as? String ?? ""
            guard url.lowercased().hasPrefix("http") else { return false }
            guard origin.isSameOrigin(as: url) else { drop("other_address"); return false }
            guard recording.exchanges.count < MCPRecording.maxExchanges else { drop("too_many_requests"); return false }
            var exchange = MCPRecording.Exchange()
            exchange.startedMs = now
            exchange.method = (request["method"] as? String ?? "GET").uppercased()
            exchange.url = MCPRedaction.url(url)
            exchange.type = params["type"] as? String ?? "Other"
            exchange.requestHeaders = MCPNetworkLog.sanitizeHeaders(request["headers"] as? [String: Any] ?? [:]).headers
            if recording.payloads, let body = request["postData"] as? String {
                exchange.requestBody = kept(MCPNetworkLog.redactBody(body, mimeType: exchange.requestHeaders["content-type"]))
            }
            pending[id] = recording.exchanges.count
            recording.exchanges.append(exchange)
        case "Network.responseReceived":
            guard let index = pending[id], let response = params["response"] as? [String: Any] else { return false }
            respond(index, response)
        case "Network.eventSourceMessageReceived":
            guard let index = pending[id] else { return false }
            let data = params["data"] as? String ?? ""
            let text = recording.payloads ? MCPNetworkLog.redactBody(data, mimeType: nil) : nil
            note("message", recording.exchanges[index].url, "\(data.utf8.count) bytes", text: text)
            guard let text else { return false }
            // The answer that plays it back: every message at once, and no reconnecting for a day.
            var block = streams[id] ?? "retry: 86400000\n\n"
            if let name = params["eventName"] as? String, !name.isEmpty, name != "message" { block += "event: \(name)\n" }
            if let last = params["eventId"] as? String, !last.isEmpty { block += "id: \(last)\n" }
            block += text.components(separatedBy: "\n").map { "data: \($0)\n" }.joined() + "\n"
            guard block.utf8.count <= MCPRecording.maxBodyBytes else { drop("too_large"); return false }
            streams[id] = block
            recording.exchanges[index].body = block
            recording.exchanges[index].bodySkipped = nil
        case "Network.loadingFinished":
            guard let index = pending[id] else { return false }
            recording.exchanges[index].durationMs = now - recording.exchanges[index].startedMs
            note("http", recording.exchanges[index].url, "\(recording.exchanges[index].status)")
            guard recording.payloads, streams[id] == nil else { pending[id] = nil; return false }
            return true
        case "Network.loadingFailed":
            guard let index = pending.removeValue(forKey: id) else { return false }
            recording.exchanges[index].durationMs = now - recording.exchanges[index].startedMs
            let error = String((params["errorText"] as? String ?? "failed").prefix(200))
            // An event stream ends this way when the page goes; what it sent is kept.
            if streams[id] == nil { recording.exchanges[index].error = error }
            note("http_failed", recording.exchanges[index].url, error)
        case "Network.webSocketCreated":
            let url = params["url"] as? String ?? ""
            guard MCPRecording.isLocalSocket(url) else { drop("other_address"); return false }
            sockets[id] = recording.sockets.count
            recording.sockets.append(.init(url: MCPRecording.socketURL(url), openedMs: now, events: []))
        case "Network.webSocketHandshakeResponseReceived": socket(id, now, .open)
        case "Network.webSocketFrameSent": frame(id, now, .sent, params)
        case "Network.webSocketFrameReceived": frame(id, now, .received, params)
        case "Network.webSocketFrameError": socket(id, now, .error)
        case "Network.webSocketClosed":
            socket(id, now, .close)
            sockets[id] = nil
        default: break
        }
        return false
    }

    private mutating func respond(_ index: Int, _ response: [String: Any]) {
        recording.exchanges[index].status = (response["status"] as? NSNumber)?.intValue ?? 0
        recording.exchanges[index].responseHeaders = MCPNetworkLog.sanitizeHeaders(response["headers"] as? [String: Any] ?? [:]).headers
        recording.exchanges[index].mimeType = response["mimeType"] as? String ?? ""
        recording.exchanges[index].bodySkipped = recording.payloads ? nil : "metadata only"
    }

    /// `text` when the recording still has room for it.
    private mutating func kept(_ text: String) -> String? {
        let size = text.utf8.count
        guard size <= MCPRecording.maxBodyBytes, bytes + size <= MCPRecording.maxTotalBytes else { drop("too_large"); return nil }
        bytes += size
        return text
    }

    private mutating func socket(_ id: String, _ now: Int, _ kind: MCPRecording.SocketEvent.Kind, bytes: Int = 0, text: String? = nil) {
        guard let index = sockets[id] else {
            if kind == .sent || kind == .received { drop("opened_before_recording") }
            return
        }
        note("socket_" + kind.rawValue, recording.sockets[index].url, bytes > 0 ? "\(bytes) bytes" : "", text: text)
        guard socketEvents < MCPRecording.maxSocketEvents else { drop("too_many_frames"); return }
        socketEvents += 1
        recording.sockets[index].events.append(.init(atMs: now, kind: kind, bytes: bytes, text: text))
    }

    private mutating func frame(_ id: String, _ now: Int, _ kind: MCPRecording.SocketEvent.Kind, _ params: [String: Any]) {
        let frame = params["response"] as? [String: Any] ?? [:]
        let data = frame["payloadData"] as? String ?? ""
        switch (frame["opcode"] as? NSNumber)?.intValue ?? 1 {
        case 1:
            socket(id, now, kind, bytes: data.utf8.count, text: recording.payloads ? kept(MCPNetworkLog.redactBody(data, mimeType: nil)) : nil)
        case 2:
            // Nothing says what is in it, so nothing can be taken out of it.
            if recording.payloads { drop("binary_frame") }
            socket(id, now, kind, bytes: data.utf8.count * 3 / 4)
        default: break  // ping, pong and the close frame; webSocketClosed tells of the end
        }
    }

    /// The body of a request `event` asked for; nil when Chromium no longer had it.
    public mutating func body(for id: String, _ body: String?, base64: Bool) {
        guard let index = pending.removeValue(forKey: id) else { return }
        guard let body else {
            // A redirect, a 204 or a HEAD has none to give.
            let empty = recording.exchanges[index].method == "HEAD" || [204, 205, 304].contains(recording.exchanges[index].status)
            recording.exchanges[index].bodySkipped = empty ? nil : "unavailable"
            if empty { recording.exchanges[index].body = "" } else { drop("body_unavailable") }
            return
        }
        let mime = recording.exchanges[index].mimeType, type = recording.exchanges[index].type
        // The page's own code and pictures play back as they are: taking words out of a script breaks it.
        if ["Script", "Stylesheet", "Image", "Font", "Media"].contains(type) || mime.hasPrefix("image/") || mime.hasPrefix("font/") || mime == "text/css" || mime.hasSuffix("javascript") {
            recording.exchanges[index].body = kept(body)
            recording.exchanges[index].bodyIsBase64 = base64
        } else if let text = MCPNetworkLog.decodeTextBody(body, base64Encoded: base64), !MCPNetworkLog.isXMLMIME(mime) {
            recording.exchanges[index].body = kept(MCPNetworkLog.redactBody(text, mimeType: mime.isEmpty ? nil : mime))
        } else {
            recording.exchanges[index].bodySkipped = "binary"
            drop("binary_body")
            return
        }
        if recording.exchanges[index].body == nil { recording.exchanges[index].bodySkipped = "too_large" }
    }

    /// A finished request whose body hasn't come yet.
    public var awaitsBodies: Bool { recording.payloads && pending.contains { recording.exchanges[$0.value].durationMs != nil } }

    public func eventsPayload(since id: Int) -> [String: Any] {
        let found = events(since: id)
        var out: [String: Any] = ["events": found.events.map { event -> [String: Any] in
            var row: [String: Any] = ["id": event.id, "kind": event.kind, "url": event.url]
            if !event.detail.isEmpty { row["detail"] = event.detail }
            if let text = event.text { row["text"] = text }
            return row
        }, "droppedEvents": found.dropped, "contentTrust": "untrusted"]
        if found.hasMore { out["hasMore"] = true }
        return out
    }

    /// The recording as it stands. What is still loading is counted.
    public func finished() -> MCPRecording {
        var out = recording
        let loading = pending.filter { streams[$0.key] == nil }.count
        if loading > 0 { out.dropped["still_loading", default: 0] += loading }
        return out
    }
}
