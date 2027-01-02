import Foundation

/// What a share link holds, in Arc's warning before Cra copies it (AppDialog.shareLink). Each kind has whole sentences:
/// its word takes its article and gender with it in Spanish or French. A language with only the old sentences, a word
/// put into each, keeps them.
public enum ShareLinkKind: CaseIterable, Sendable {
    case folder, group, splitView, easel

    private var name: String {
        switch self {
        case .folder: L10n.tr("Folder")
        case .group: L10n.tr("Group")
        case .splitView: L10n.tr("Split View")
        case .easel: L10n.tr("Easel")
        }
    }

    public var question: String {
        let old = L10n.tr("Send this \(name) to anyone, on any browser.")
        return switch self {
        case .folder: L10n.tr("Send this Folder to anyone, on any browser.", otherwise: old)
        case .group: L10n.tr("Send this Group to anyone, on any browser.", otherwise: old)
        case .splitView: L10n.tr("Send this Split View to anyone, on any browser.", otherwise: old)
        case .easel: L10n.tr("Send this Easel to anyone, on any browser.", otherwise: old)
        }
    }

    public var message: String {
        let old = L10n.tr("Anyone with this link can view your \(name). Viewers won’t receive future updates and this permalink cannot be deleted.")
        return switch self {
        case .folder: L10n.tr("Anyone with this link can view your Folder. Viewers won’t receive future updates and this permalink cannot be deleted.", otherwise: old)
        case .group: L10n.tr("Anyone with this link can view your Group. Viewers won’t receive future updates and this permalink cannot be deleted.", otherwise: old)
        case .splitView: L10n.tr("Anyone with this link can view your Split View. Viewers won’t receive future updates and this permalink cannot be deleted.", otherwise: old)
        case .easel: L10n.tr("Anyone with this link can view your Easel. Viewers won’t receive future updates and this permalink cannot be deleted.", otherwise: old)
        }
    }

    public var copyButton: String {
        let old = L10n.tr("Copy Link to \(name)")
        return switch self {
        case .folder: L10n.tr("Copy Link to Folder", otherwise: old)
        case .group: L10n.tr("Copy Link to Group", otherwise: old)
        case .splitView: L10n.tr("Copy Link to Split View", otherwise: old)
        case .easel: L10n.tr("Copy Link to Easel", otherwise: old)
        }
    }
}
