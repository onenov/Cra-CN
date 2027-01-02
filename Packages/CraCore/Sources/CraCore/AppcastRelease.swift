import Foundation

/// One release in a Sparkle feed.
public struct AppcastRelease: Equatable, Sendable {
    /// First build on Chrome's engine, used by feeds with an upgrade floor.
    public static let firstEngineBuild = "202611161309"

    /// "0.1.43" (`sparkle:shortVersionString`).
    public var version: String
    /// "202611131845" (`sparkle:version`), what Sparkle compares.
    public var build: String
    /// The update archive (`Cra.zip`, `Cra-Intel.zip`).
    public var archiveURL: String
    /// The oldest build that may install it (`sparkle:minimumUpdateVersion`), and the oldest macOS it runs on
    /// (`sparkle:minimumSystemVersion`).
    public var minimumUpdateBuild: String?
    public var minimumSystem: String?

    public init(version: String, build: String, archiveURL: String, minimumUpdateBuild: String? = nil, minimumSystem: String? = nil) {
        self.version = version
        self.build = build
        self.archiveURL = archiveURL
        self.minimumUpdateBuild = minimumUpdateBuild
        self.minimumSystem = minimumSystem
    }

    /// The releases in a feed, in its order. An item without a version or an archive is left out.
    public static func parse(_ data: Data) -> [AppcastRelease] {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.releases
    }
}

private final class FeedReader: NSObject, XMLParserDelegate {
    var releases: [AppcastRelease] = []
    private var inItem = false
    private var text = ""
    private var version: String?
    private var build: String?
    private var archive: String?
    private var minimumUpdate: String?
    private var minimumSystem: String?

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        text = ""
        switch qualifiedName ?? name {
        case "item":
            inItem = true
            (version, build, archive) = (nil, nil, nil)
            (minimumUpdate, minimumSystem) = (nil, nil)
        case "enclosure" where inItem && attributes["sparkle:deltaFrom"] == nil:
            archive = attributes["url"]
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch qualifiedName ?? name {
        case "sparkle:shortVersionString" where inItem: version = value
        case "sparkle:version" where inItem: build = value
        case "sparkle:minimumUpdateVersion" where inItem: minimumUpdate = value
        case "sparkle:minimumSystemVersion" where inItem: minimumSystem = value
        case "item":
            inItem = false
            if let version, let build, let archive {
                releases.append(AppcastRelease(version: version, build: build, archiveURL: archive,
                                               minimumUpdateBuild: minimumUpdate, minimumSystem: minimumSystem))
            }
        default:
            break
        }
        text = ""
    }
}
