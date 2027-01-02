import Foundation
import Testing
@testable import CraCore

/// How an agent names a folder (folder_rename, folder_delete, tab_move): two folders with the same name in a space made
/// all three change the first one without a word (Discussion #1856).
struct MCPFolderLookupTests {
    private static let work = MCPFolderLookup.Folder(id: UUID(), path: ["Work"], tabs: 3)
    private static let nested = MCPFolderLookup.Folder(id: UUID(), path: ["Clients", "Work"], tabs: 1)
    private static let clients = MCPFolderLookup.Folder(id: UUID(), path: ["Clients"], tabs: 1)
    private static let empty = MCPFolderLookup.Folder(id: UUID(), path: ["Read later"], tabs: 0)
    private static let all = [work, clients, nested, empty]

    @Test func aNameOnlyOneFolderHasFindsIt() {
        #expect(MCPFolderLookup.find("read LATER", in: Self.all, space: "Home") == .found(Self.empty.id))
    }

    @Test(.bug("https://github.com/crabrowser/cra/discussions/1856"))
    func aNameTwoFoldersHaveIsNeverGuessed() {
        guard case .refused(let message) = MCPFolderLookup.find("Work", in: Self.all, space: "Home") else {
            Issue.record("took one of the two"); return
        }
        #expect(message.hasPrefix("2 folders are called Work in Home."))
        #expect(message.contains("Work (3 tabs): \(Self.work.id.uuidString)"))
        #expect(message.contains("Clients / Work (1 tab): \(Self.nested.id.uuidString)"))
    }

    @Test func thePathTabsListShowsPicksOne() {
        #expect(MCPFolderLookup.find("Clients / Work", in: Self.all, space: "Home") == .found(Self.nested.id))
        #expect(MCPFolderLookup.find("clients/work", in: Self.all, space: "Home") == .found(Self.nested.id))
    }

    @Test func anIDPicksOneInEitherCase() {
        #expect(MCPFolderLookup.find(Self.work.id.uuidString, in: Self.all, space: "Home") == .found(Self.work.id))
        #expect(MCPFolderLookup.find(Self.nested.id.uuidString.lowercased(), in: Self.all, space: "Home") == .found(Self.nested.id))
    }

    @Test func aFolderWhoseOwnNameHasASlashIsFoundByIt() {
        let slash = MCPFolderLookup.Folder(id: UUID(), path: ["UI/UX"], tabs: 0)
        #expect(MCPFolderLookup.find("UI/UX", in: [Self.work, slash], space: "Home") == .found(slash.id))
    }

    @Test func aNameNoFolderHasListsThem() {
        #expect(MCPFolderLookup.find("Nope", in: Self.all, space: "Home")
            == .refused("No folder is called Nope in Home. Folders: Work, Clients, Clients / Work, Read later."))
        #expect(MCPFolderLookup.find("Nope", in: [], space: "Home") == .refused("No folder is called Nope in Home. Folders: none."))
        #expect(MCPFolderLookup.find(UUID().uuidString, in: [Self.empty], space: "Home") != .found(Self.empty.id))
    }
}
