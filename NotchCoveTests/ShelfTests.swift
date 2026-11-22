import Foundation
import Testing
import UniformTypeIdentifiers
@testable import NotchCove

struct ShelfLogicTests {
    @Test func preferenceOrderFileBeforeURLBeforeText() {
        #expect(ShelfLogic.preference(for: [UTType.plainText.identifier, UTType.fileURL.identifier]) == .fileURL)
        #expect(ShelfLogic.preference(for: [UTType.plainText.identifier, UTType.url.identifier]) == .url)
        #expect(ShelfLogic.preference(for: [UTType.png.identifier, UTType.utf8PlainText.identifier]) == .text)
        #expect(ShelfLogic.preference(for: [UTType.png.identifier]) == .image(.png))
        #expect(ShelfLogic.preference(for: [UTType.pdf.identifier]) == .data(.pdf))
        #expect(ShelfLogic.preference(for: []) == nil)
    }

    @Test func textThatIsOnlyALinkBecomesALink() {
        #expect(ShelfLogic.webURL(fromText: "  https://apple.com/de/mac \n")?.host() == "apple.com")
        #expect(ShelfLogic.webURL(fromText: "Schau mal https://apple.com") == nil)
        #expect(ShelfLogic.webURL(fromText: "ftp://example.com") == nil)
        #expect(ShelfLogic.webURL(fromText: "kein link") == nil)
    }

    @Test func textTitles() {
        #expect(ShelfLogic.title(forText: "\n\n  Erste Zeile  \nZweite") == "Erste Zeile")
        #expect(ShelfLogic.title(forText: "   ") == "Text")
        let long = String(repeating: "a", count: 100)
        let title = ShelfLogic.title(forText: long, limit: 20)
        #expect(title.count == 20 && title.hasSuffix("…"))
        #expect(ShelfLogic.title(forLink: URL(string: "https://www.github.com/x")!) == "github.com")
    }

    @Test func uniqueFileNamesLikeFinder() {
        #expect(ShelfLogic.uniqueFileName("Bild.png", existing: []) == "Bild.png")
        #expect(ShelfLogic.uniqueFileName("Bild.png", existing: ["Bild.png"]) == "Bild 2.png")
        #expect(ShelfLogic.uniqueFileName("Bild.png", existing: ["Bild.png", "Bild 2.png"]) == "Bild 3.png")
        #expect(ShelfLogic.uniqueFileName("Bild 2.png", existing: ["Bild 2.png"]) == "Bild 3.png")
        #expect(ShelfLogic.uniqueFileName("Notiz", existing: ["Notiz"]) == "Notiz 2")
    }

    @Test func sanitizesFileNames() {
        #expect(ShelfLogic.sanitizedFileName("a/b:c") == "a-b-c")
        #expect(ShelfLogic.sanitizedFileName("   ") == "Objekt")
    }

    @Test func cleanupPolicy() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let old = (id: UUID(), createdAt: now.addingTimeInterval(-2 * 86_400))
        let fresh = (id: UUID(), createdAt: now.addingTimeInterval(-3600))
        #expect(ShelfLogic.expiredIDs([old, fresh], policy: .never, now: now).isEmpty)
        #expect(ShelfLogic.expiredIDs([old, fresh], policy: .oneDay, now: now) == [old.id])
        #expect(ShelfLogic.expiredIDs([old, fresh], policy: .sevenDays, now: now).isEmpty)
    }

    @Test func sortIndexBetweenNeighbours() {
        #expect(ShelfLogic.sortIndex(between: 1, and: 2) == 1.5)
        #expect(ShelfLogic.sortIndex(between: nil, and: 0) == -1)
        #expect(ShelfLogic.sortIndex(between: 3, and: nil) == 4)
    }
}

/// Echter Store, aber im Speicher und mit eigenem temporären Ordner.
struct ShelfStoreTests {
    let base: URL
    let store: ShelfStore

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("NotchCoveTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        store = ShelfStore(inMemory: true, baseDirectory: base)
    }

    private func makeFile(_ name: String, contents: String = "x") throws -> URL {
        let url = base.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func startsWithOneTab() {
        #expect(store.tabs.count == 1)
        #expect(store.currentTabID == store.tabs.first?.id)
    }

    @Test func addsNewestFirstAndKeepsDragOrder() throws {
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        store.add([.file(a), .file(b)])
        store.add([.text("Hallo")])
        #expect(store.items(inTab: store.currentTabID).map(\.title) == ["Hallo", "a.txt", "b.txt"])
    }

    @Test func fileIsReferencedNotCopiedAndSurvivesMove() throws {
        let file = try makeFile("Bericht.pdf")
        let item = try #require(store.add([.file(file)]).first)
        #expect(store.fileURL(for: item)?.lastPathComponent == "Bericht.pdf")

        let moved = base.appendingPathComponent("Ordner", isDirectory: true)
        try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: moved.appendingPathComponent("Bericht.pdf"))
        #expect(store.fileURL(for: item)?.deletingLastPathComponent().lastPathComponent == "Ordner")
    }

    @Test func removingAnItemNeverDeletesTheOriginal() throws {
        let file = try makeFile("wichtig.txt")
        let item = try #require(store.add([.file(file)]).first)
        store.remove([item.id])
        #expect(store.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func ownedFilesGetUniqueNamesAndAreCleanedUp() throws {
        let temp1 = try makeFile("tmp1.png"), temp2 = try makeFile("tmp2.png")
        let items = store.add([.data(tempFile: temp1, suggestedName: "Bild.png"),
                               .data(tempFile: temp2, suggestedName: "Bild.png")])
        let names = Set(items.compactMap(\.storedFileName))
        #expect(names == ["Bild.png", "Bild 2.png"])

        let owned = try #require(items.first.flatMap(store.fileURL(for:)))
        store.remove(Set(items.map(\.id)))
        #expect(!FileManager.default.fileExists(atPath: owned.path(percentEncoded: false)))
    }

    @Test func duplicatesMoveToFrontInsteadOfDoubling() throws {
        let file = try makeFile("a.txt")
        store.add([.file(file)])
        store.add([.text("x")])
        store.add([.file(file)])
        #expect(store.items.count == 2)
        #expect(store.items(inTab: store.currentTabID).first?.title == "a.txt")
    }

    @Test func linksFromTextAndTitles() {
        let item = store.add([.link(URL(string: "https://www.apple.com/de")!)]).first
        #expect(item?.title == "apple.com")
        #expect(item.flatMap(store.webURL(for:))?.absoluteString == "https://www.apple.com/de")
    }

    @Test func tabsMoveRenameDelete() throws {
        let first = try #require(store.tabs.first)
        let school = store.addTab(name: "Schule")
        let item = try #require(store.add([.text("Hausaufgabe")]).first)
        store.move([item.id], toTab: school.id)
        #expect(store.items(inTab: school.id).count == 1)
        #expect(store.items(inTab: first.id).isEmpty)

        store.renameTab(school.id, to: "  Projekt ")
        #expect(store.tabs.last?.name == "Projekt")

        store.deleteTab(school.id)
        #expect(store.tabs.count == 1)
        #expect(store.items(inTab: first.id).count == 1, "Einträge wandern in den verbleibenden Tab")

        store.deleteTab(first.id)
        #expect(store.tabs.count == 1, "Der letzte Tab bleibt bestehen")
    }

    @Test func renameIgnoresEmptyNames() throws {
        let item = try #require(store.add([.text("abc")]).first)
        store.rename(item.id, to: "   ")
        #expect(store.item(withID: item.id)?.title == "abc")
        store.rename(item.id, to: "Neu")
        #expect(store.item(withID: item.id)?.title == "Neu")
    }

    @Test func cleanupRemovesExpired() throws {
        let item = try #require(store.add([.text("alt")]).first)
        store.cleanUp(policy: .oneDay, now: .now.addingTimeInterval(2 * 86_400))
        #expect(store.item(withID: item.id) == nil)
    }
}

struct DropZoneSettingsTests {
    @Test func allZonesEnabledByDefaultInOrder() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        #expect(settings.enabledDropZones == [.shelf, .airDrop, .share, .actions])
        settings.dropZoneLayout.setEnabled(false, for: DropZoneKind.share.rawValue)
        #expect(AppSettings(defaults: defaults).enabledDropZones == [.shelf, .airDrop, .actions])
        #expect(settings.shelfCleanup == .never)
        #expect(!settings.shelfRemoveAfterDragOut)
    }
}
