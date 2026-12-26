import Foundation
import Testing

struct HistoryTests {
    private static let MB: Int64 = 1_000_000
    private let classifier = Classifier(home: "/Users/me", listNames: {
        $0 == "/Users/me/code/web" ? ["package.json"] : []
    })

    private func snapshot(_ folders: [String: Int64], files: [String: Int64] = [:]) -> Snapshot {
        Snapshot(date: .now, rootPath: "/Users/me", totalSize: (folders[""] ?? 0) * Self.MB, hasFullAccess: true,
                 folders: folders.mapValues { $0 * Self.MB }, files: files.mapValues { $0 * Self.MB })
    }

    private func changes(_ old: Snapshot, _ new: Snapshot) -> [String] {
        new.changes(since: old, classifier: classifier).map { "\($0.path) \($0.delta / Self.MB)" }
    }

    @Test func snapshotSkipsSmallItems() {
        let root = folder("/Users/me", id: 1, [
            folder("a", id: 2, [file("big", 30 * Self.MB, id: 3), file("small", 5 * Self.MB, id: 4)]),
        ])
        let snapshot = Snapshot(root: root, date: .now, hasFullAccess: true)
        #expect(snapshot.folders == ["": 35 * Self.MB, "a": 35 * Self.MB])
        #expect(snapshot.files == ["a/big": 30 * Self.MB])
    }

    @Test func deepestChangedFolderIsShown() {
        let old = snapshot(["": 1000, "a": 500, "a/b": 400, "a/b/c": 300])
        let new = snapshot(["": 1200, "a": 700, "a/b": 600, "a/b/c": 500])
        #expect(changes(old, new) == ["a/b/c 200"])
    }

    /// Growth in one place and shrinkage in another must not cancel out.
    @Test func oppositeChangesAreBothShown() {
        let old = snapshot(["": 1000, "a": 500, "b": 500])
        let new = snapshot(["": 1000, "a": 800, "b": 200])
        #expect(changes(old, new) == ["a 300", "b -300"])
    }

    @Test func remainderIsShownOnParent() throws {
        let old = snapshot(["": 1000, "a": 500, "a/b": 100])
        let new = snapshot(["": 1400, "a": 900, "a/b": 300])
        #expect(changes(old, new) == ["a 200", "a/b 200"])
        #expect(new.changes(since: old, classifier: classifier).first?.isRemainder == true)
    }

    @Test func newAndGoneAreShownWhole() {
        let old = snapshot(["": 1000, "gone": 300, "gone/x": 200])
        let new = snapshot(["": 1100, "new": 400, "new/x": 350], files: [:])
        #expect(changes(old, new) == ["new 400", "gone -300"])
    }

    @Test func knownCategoriesAreNotSplit() {
        let old = snapshot(["": 1000, "Library": 500, "Library/Caches": 400, "Library/Caches/Arc": 300,
                            "Library/Caches/Arc/Cache": 300, "code": 200, "code/web": 200,
                            "code/web/node_modules": 200, "code/web/node_modules/x": 100])
        let new = snapshot(["": 1400, "Library": 700, "Library/Caches": 600, "Library/Caches/Arc": 500,
                            "Library/Caches/Arc/Cache": 500, "code": 400, "code/web": 400,
                            "code/web/node_modules": 400, "code/web/node_modules/x": 300])
        #expect(changes(old, new) == ["Library/Caches/Arc 200", "code/web/node_modules 200"])
    }

    @Test func smallChangesAreIgnored() {
        #expect(changes(snapshot(["": 1000, "a": 500]), snapshot(["": 1040, "a": 540])).isEmpty)
    }

    @Test func fileChangeIsShown() {
        let old = snapshot(["": 1000, "vm": 500], files: ["vm/disk": 500])
        let new = snapshot(["": 2000, "vm": 1500], files: ["vm/disk": 1500])
        #expect(changes(old, new) == ["vm/disk 1000"])
    }

    @Test func storeKeepsPlacesApartAndNewestFirst() throws {
        let store = SnapshotStore(folder: try TemporaryFolder().url.appending(path: "snapshots"))
        #expect(store.list(rootPath: "/Users/me").isEmpty)
        for (seconds, root) in [(100, "/Users/me"), (300, "/Users/me"), (200, "/other")] {
            try store.save(Snapshot(
                date: Date(timeIntervalSince1970: Double(seconds)), rootPath: root, totalSize: 1, hasFullAccess: false,
                folders: ["": 1], files: [:]))
        }
        let saved = store.list(rootPath: "/Users/me")
        #expect(saved.map(\.date.timeIntervalSince1970) == [300, 100])
        #expect(try store.load(saved[0]).rootPath == "/Users/me")
        let mode = try FileManager.default.attributesOfItem(
            atPath: saved[0].url.deletingLastPathComponent().path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @MainActor
    @Test func brokenSnapshotIsReported() async throws {
        let temp = try TemporaryFolder()
        let url = try temp.file("1000.plist", size: 10)
        let saved = SavedSnapshot(url: url, date: .now)
        let model = HistoryModel(
            current: snapshot(["": 1]), earlier: [saved], saveError: nil,
            store: SnapshotStore(folder: temp.url), classifier: classifier)
        await model.compare(with: saved)
        guard case .failed = model.state else {
            Issue.record("Expected a read error")
            return
        }
    }

    @Test func changeIsLocatedInTree() {
        let root = folder("/Users/me", id: 1, [folder("a", id: 2, [folder("b", id: 3, [file("c", 10, id: 4)])])])
        #expect(root.locate("a/b/c")?.folders.map(\.name) == ["a", "b"])
        #expect(root.locate("a")?.folders.isEmpty == true)
        #expect(root.locate("a/none") == nil)
    }
}
