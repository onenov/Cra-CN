import Foundation

/// Answers a local page from an MCPRecording instead of its server (page_recording replay, #3222).
public struct MCPReplay: Sendable {
    public enum Answer {
        case fulfill([String: Any])
        case fail(reason: String)
        /// Not the recording's to answer: it goes to the network.
        case pass
    }

    public struct Mismatch: Equatable, Sendable {
        public let what: String
        public let method: String
        public let url: String
        public init(what: String, method: String = "", url: String) { self.what = what; self.method = method; self.url = url }
    }
    public static let mismatchLimit = 200

    public let id: String
    public let recording: MCPRecording
    /// What the recording doesn't have fails, instead of reaching the network.
    public let strict: Bool
    public let ownerID: UUID?
    public private(set) var answered = 0
    public private(set) var mismatches: [Mismatch] = []
    public private(set) var moreMismatches = 0
    private let origin: LoopbackOrigin
    private let places: [String: [Int]]
    private var used: Set<Int> = []

    public init?(id: String, recording: MCPRecording, strict: Bool, ownerID: UUID?) {
        guard recording.replayProblem == nil, let origin = LoopbackOrigin(urlString: recording.origin) else { return nil }
        self.id = id
        self.recording = recording
        self.strict = strict
        self.ownerID = ownerID
        self.origin = origin
        places = Dictionary(grouping: recording.exchanges.indices) { Self.place(recording.exchanges[$0].method, recording.exchanges[$0].url) }
    }

    private static func place(_ method: String, _ url: String) -> String { method.uppercased() + " " + url }

    public mutating func note(_ mismatch: Mismatch) {
        if mismatches.count < Self.mismatchLimit { mismatches.append(mismatch) } else { moreMismatches += 1 }
    }

    /// The answer to a request the page makes. The same request again gets the next recorded answer, and once those are
    /// used up the last one, so a page that polls once more than it did still works.
    public mutating func answer(method: String, url: String, body: String?, mainDocument: Bool) -> Answer {
        // The user or the agent takes the tab elsewhere: a replay never holds it.
        if mainDocument, !origin.isSameOrigin(as: url) { return .pass }
        let shown = MCPRedaction.url(url)
        var found = origin.isSameOrigin(as: url) ? places[Self.place(method, shown)] ?? [] : []
        if let body {
            let same = found.filter { recording.exchanges[$0].requestBody == MCPNetworkLog.redactBody(body, mimeType: recording.exchanges[$0].requestHeaders["content-type"]) }
            if !same.isEmpty { found = same }
        }
        guard let index = found.first(where: { !used.contains($0) }) ?? found.last else { return miss("not_recorded", method, shown) }
        let exchange = recording.exchanges[index]
        if exchange.error != nil {
            used.insert(index); answered += 1
            return .fail(reason: "Failed")
        }
        guard exchange.status >= 200, let text = exchange.body ?? (exchange.bodySkipped == nil ? "" : nil) else { return miss("no_payload", method, shown) }
        used.insert(index)
        answered += 1
        return .fulfill([
            "responseCode": exchange.status,
            "responseHeaders": Self.headers(exchange).map { ["name": $0.name, "value": $0.value] },
            "body": exchange.bodyIsBase64 ? text : Data(text.utf8).base64EncodedString(),
        ])
    }

    private mutating func miss(_ what: String, _ method: String, _ url: String) -> Answer {
        note(Mismatch(what: what, method: method, url: url))
        return strict ? .fail(reason: "BlockedByClient") : .pass
    }

    /// The transport's own headers describe bytes that aren't sent again, and a header the redaction emptied says nothing.
    private static let transport: Set<String> = ["content-encoding", "content-length", "transfer-encoding", "connection", "keep-alive", "upgrade", "trailer", "te",
                                                 "set-cookie", "strict-transport-security", "alt-svc", "clear-site-data", "nel", "report-to"]

    static func headers(_ exchange: MCPRecording.Exchange) -> [(name: String, value: String)] {
        var out = exchange.responseHeaders.filter { !transport.contains($0.key) && !$0.value.contains("…") }
        if out["content-type"] == nil, !exchange.mimeType.isEmpty { out["content-type"] = exchange.mimeType }
        out["cache-control"] = "no-store"
        return out.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    public func payload(status: String) -> [String: Any] {
        var out = recording.summary
        out["status"] = status
        out["recording"] = id
        out["strict"] = strict
        out["answered"] = answered
        out["mismatches"] = mismatches.map { miss -> [String: Any] in
            miss.method.isEmpty ? ["what": miss.what, "url": miss.url] : ["what": miss.what, "method": miss.method, "url": miss.url]
        }
        if moreMismatches > 0 { out["moreMismatches"] = moreMismatches }
        out["contentTrust"] = "untrusted"
        return out
    }

    // MARK: WebSockets

    /// Chromium can't answer a WebSocket for a page, so the page gets a WebSocket that plays the recorded one: what the
    /// server sent, in order and at its pace, each part after the page sent as many messages as it had then.
    public func socketScript() throws -> String {
        let tape = recording.sockets.map { socket -> [String: Any] in
            ["url": socket.url, "events": socket.events.map { event -> [String: Any] in
                var out: [String: Any] = ["at": event.atMs, "kind": event.kind.rawValue]
                if let text = event.text { out["text"] = text }
                return out
            }]
        }
        let data = try JSONSerialization.data(withJSONObject: tape, options: [.sortedKeys, .withoutEscapingSlashes])
        return MCPInitScript.source(Self.player + "(\(String(decoding: data, as: UTF8.self)), \(strict));", for: origin)
    }

    /// Ends the replay in the page and its frames: the real WebSocket is back, and the played ones close, so the page
    /// connects again. Returns what the page asked for and the recording didn't have.
    public static let stopExpression = """
    (function walk(w, out) {
      try { if (w.__craReplay) out.push(...w.__craReplay.stop()); } catch (_) {}
      for (let i = 0; i < w.length; i++) walk(w[i], out);
      return out;
    })(window, [])
    """

    /// The page's word for it, so bounded and redacted like anything else it says.
    public static func socketMismatches(_ value: Any?) -> [Mismatch] {
        (value as? [[String: Any]] ?? []).prefix(mismatchLimit).compactMap { row in
            guard let what = row["what"] as? String, ["socket", "extra_message"].contains(what), let url = row["url"] as? String else { return nil }
            return Mismatch(what: what, url: MCPRecording.socketURL(String(url.prefix(500))))
        }
    }

    private static let player = """
    (function (tape, strict) {
      if (window.__craReplay) return;
      const Real = window.WebSocket, live = new Set(), misses = [];
      const miss = (what, at) => { if (misses.length < 200) misses.push({what, url: at.origin + at.pathname}); };
      const place = at => at.host + at.pathname;
      const reels = tape.map(reel => ({events: reel.events, place: place(new URL(reel.url)), used: false}));
      const wait = ms => new Promise(done => setTimeout(done, ms));
      class Replayed extends EventTarget {
        #outbox = 0; #wake = null; #failed = false; #at;
        constructor(url, protocols) {
          super();
          const at = new URL(url, location.href);
          at.protocol = at.protocol.replace('http', 'ws');
          const reel = reels.find(r => !r.used && r.place === place(at));
          if (!reel) {
            miss('socket', at);
            if (!strict) return protocols === undefined ? new Real(url) : new Real(url, protocols);
          }
          this.#at = at;
          this.url = at.href; this.readyState = 0; this.bufferedAmount = 0; this.binaryType = 'blob'; this.extensions = '';
          this.protocol = [].concat(protocols === undefined ? [] : protocols)[0] || '';
          live.add(this);
          if (reel) { reel.used = true; this.#play(reel.events); } else setTimeout(() => this.drop(), 0);
        }
        async #play(events) {
          let last = events.length ? events[0].at : 0;
          for (const event of events) {
            if (event.kind === 'sent') {
              while (!this.#outbox && this.readyState < 2) await new Promise(done => this.#wake = done);
              this.#outbox--;
            } else {
              await wait(Math.min(2000, Math.max(0, event.at - last)));
              if (this.readyState > 1) return;
              if (event.kind === 'open') { this.readyState = 1; this.dispatchEvent(new Event('open')); }
              else if (event.kind === 'received') { if (event.text !== undefined) this.dispatchEvent(new MessageEvent('message', {data: event.text, origin: this.#at.origin})); }
              else if (event.kind === 'error') this.#failed = true;
              else if (event.kind === 'close') { if (this.readyState === 1 && !this.#failed) this.#end(1000, '', true); else this.drop(); }
            }
            if (this.readyState > 1) return;
            last = event.at;
          }
          this.done = true;
        }
        #end(code, reason, wasClean) {
          if (this.readyState === 3) return;
          this.readyState = 3; live.delete(this);
          if (this.#wake) this.#wake();
          this.dispatchEvent(new CloseEvent('close', {code, reason, wasClean}));
        }
        drop() {
          if (this.readyState === 3) return;
          this.readyState = 2;
          this.dispatchEvent(new Event('error'));
          this.#end(1006, '', false);
        }
        send() {
          if (this.readyState === 0) throw new DOMException("Failed to execute 'send' on 'WebSocket': Still in CONNECTING state.", 'InvalidStateError');
          if (this.readyState !== 1) return;
          if (this.done) { miss('extra_message', this.#at); return; }
          this.#outbox++;
          if (this.#wake) this.#wake();
        }
        close(code, reason) {
          if (this.readyState > 1) return;
          this.readyState = 2;
          setTimeout(() => this.#end(code === undefined ? 1005 : code, reason || '', true), 0);
        }
      }
      for (const name of ['open', 'message', 'error', 'close']) {
        const set = new WeakMap();
        Object.defineProperty(Replayed.prototype, 'on' + name, {
          get() { return set.get(this) || null; },
          set(listener) {
            if (set.get(this)) this.removeEventListener(name, set.get(this));
            if (typeof listener === 'function') { set.set(this, listener); this.addEventListener(name, listener); } else set.delete(this);
          }
        });
      }
      ['CONNECTING', 'OPEN', 'CLOSING', 'CLOSED'].forEach((name, value) => {
        Object.defineProperty(Replayed, name, {value}); Object.defineProperty(Replayed.prototype, name, {value});
      });
      Object.defineProperty(Replayed, 'name', {value: 'WebSocket'});
      window.WebSocket = Replayed;
      Object.defineProperty(window, '__craReplay', {configurable: true, value: {stop() {
        window.WebSocket = Real; delete window.__craReplay;
        for (const socket of [...live]) socket.drop();
        return misses;
      }}});
    })
    """
}
