import Foundation
import Testing

/// A fake home folder and a fake Trash inside a temporary folder.
private struct Sandbox {
    let temp: TemporaryFolder
    let home: String
    let trash: String
    let journal: Journal
    let cleaner: Cleaner

    init(moveToTrash: Cleaner.MoveToTrash? = nil) throws {
        temp = try TemporaryFolder()
        try temp.folder("home")
        try temp.folder("trash")
        // The temporary folder is behind a link, /var → /private/var, and we need the real path.
        let resolved = try #require(realpath(temp.url.path, nil))
        defer { free(resolved) }
        let root = String(cString: resolved)
        home = root + "/home"
        let trash = root + "/trash"
        self.trash = trash
        journal = Journal(url: URL(filePath: root + "/log/journal.jsonl"))
        cleaner = Cleaner(
            policy: CleaningPolicy(home: home, ownPaths: []), classifier: Classifier(home: home), journal: journal,
            moveToTrash: moveToTrash ?? { url in
                let target = URL(filePath: trash + "/" + url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: target)
                return target
            })
    }

    /// Describes an item the way the scanner would see it.
    func item(_ relative: String, category: Category? = nil) throws -> CleaningItem {
        let path = home + "/" + relative
        var info = stat()
        try #require(lstat(path, &info) == 0)
        let isFolder = info.st_mode & S_IFMT == S_IFDIR
        return CleaningItem(
            path: path, id: FileID(device: info.st_dev, inode: info.st_ino), isFolder: isFolder, size: 1,
            category: category ?? Classifier(home: home).category(of: path, isFolder: isFolder))
    }

    func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: home + "/" + relative) }
    var trashedNames: [String] { (try? FileManager.default.contentsOfDirectory(atPath: trash)) ?? [] }
}

struct CleanerTests {
    @Test func folderGoesToTrashAndJournal() throws {
        let box = try Sandbox()
        try box.temp.folder("home/web/node_modules")
        try box.temp.file("home/web/package.json", size: 10)
        try box.temp.file("home/web/node_modules/lib.js", size: 10)

        let result = try #require(box.cleaner.clean([box.item("web/node_modules")]).first)
        #expect(result.outcome == .trashed(to: box.trash + "/node_modules"))
        #expect(!box.exists("web/node_modules"))
        #expect(box.exists("web/package.json"))
        #expect(FileManager.default.fileExists(atPath: box.trash + "/node_modules/lib.js"))

        let entries = box.journal.entries()
        #expect(entries.map(\.event) == [.trashed, .started])
        #expect(entries.first?.path == box.home + "/web/node_modules")
        #expect(entries.first?.trashPath == box.trash + "/node_modules")
        #expect(entries.first?.category == Category.nodeModules.id)
    }

    @Test func fileGoesToTrash() throws {
        let box = try Sandbox()
        try box.temp.file("home/big.bin", size: 10)
        #expect(box.cleaner.clean([try box.item("big.bin")]).first?.isTrashed == true)
        #expect(box.trashedNames == ["big.bin"])
    }

    @Test func missingObjectIsRejected() throws {
        let box = try Sandbox()
        try box.temp.folder("home/old")
        let item = try box.item("old")
        try FileManager.default.moveItem(atPath: item.path, toPath: item.path + "-renamed")
        #expect(box.cleaner.clean([item]).first?.outcome == .rejected(.missing))
        #expect(box.exists("old-renamed"))
    }

    @Test func replacedObjectIsRejected() throws {
        let box = try Sandbox()
        try box.temp.folder("home/data")
        let item = try box.item("data")
        try FileManager.default.moveItem(atPath: item.path, toPath: item.path + "-old")
        try box.temp.folder("home/data")
        try box.temp.file("home/data/new", size: 10)
        #expect(box.cleaner.clean([item]).first?.outcome == .rejected(.changed))
        #expect(box.exists("data/new"))
        #expect(box.trashedNames.isEmpty)
    }

    @Test func objectReplacedByLinkIsRejected() throws {
        let box = try Sandbox()
        try box.temp.folder("home/data")
        try box.temp.folder("home/important")
        let item = try box.item("data")
        try FileManager.default.moveItem(atPath: item.path, toPath: item.path + "-old")
        try FileManager.default.createSymbolicLink(atPath: item.path, withDestinationPath: box.home + "/important")
        #expect(box.cleaner.clean([item]).first?.outcome == .rejected(.changed))
        #expect(box.exists("important"))
    }

    /// The parent folder was replaced by a link: the item is the same, but the path leads elsewhere.
    @Test func linkInParentPathIsRejected() throws {
        let box = try Sandbox()
        try box.temp.folder("home/project/cache")
        let item = try box.item("project/cache")
        try FileManager.default.moveItem(atPath: box.home + "/project", toPath: box.home + "/moved")
        try FileManager.default.createSymbolicLink(
            atPath: box.home + "/project", withDestinationPath: box.home + "/moved")
        #expect(box.cleaner.clean([item]).first?.outcome == .rejected(.pathHasLink))
        #expect(box.exists("moved/cache"))
    }

    /// package.json is gone, so node_modules can no longer be restored with one command.
    @Test func increasedRiskIsRejected() throws {
        let box = try Sandbox()
        try box.temp.folder("home/web/node_modules")
        try box.temp.file("home/web/package.json", size: 10)
        let item = try box.item("web/node_modules")
        #expect(item.category == .nodeModules)
        try FileManager.default.moveItem(atPath: box.home + "/web/package.json", toPath: box.home + "/package.json")
        #expect(box.cleaner.clean([item]).first?.outcome == .rejected(.riskIncreased(.unknown)))
        #expect(box.exists("web/node_modules"))
    }

    /// Even if a forbidden path somehow ends up in the list with someone else's category.
    @Test(arguments: [
        "Library/Containers/com.docker.docker", "Library/Containers/com.docker.docker/Data", "Library/Containers",
        "Library", ".ssh", "Documents", "web/.git", ".Trash/old", "Pictures/My.photoslibrary",
    ])
    func protectedPathsSurvive(relative: String) throws {
        let box = try Sandbox()
        try box.temp.folder("home/" + relative)
        try box.temp.folder("home/Library/Containers/com.docker.docker")
        let result = try #require(box.cleaner.clean([try box.item(relative, category: .packageCache)]).first)
        #expect(!result.isTrashed)
        #expect(box.exists(relative))
        #expect(box.trashedNames.isEmpty)
    }

    @Test func homeAndOutsideSurvive() throws {
        let box = try Sandbox()
        try box.temp.folder("outside")
        for relative in [".", "../outside", "../home"] {
            #expect(box.cleaner.clean([try box.item(relative, category: .unknown)]).first?.isTrashed == false)
        }
        #expect(FileManager.default.fileExists(atPath: box.temp.url.path + "/outside"))
        #expect(box.trashedNames.isEmpty)
    }

    @Test func nothingIsDeletedWithoutJournal() throws {
        let box = try Sandbox()
        try box.temp.folder("home/data")
        // There is a file where the log folder should be, so the log cannot be written.
        try box.temp.file("log", size: 1)
        let result = try #require(box.cleaner.clean([try box.item("data")]).first)
        #expect(!result.isTrashed)
        #expect(box.exists("data"))
    }

    @Test func oneFailureDoesNotStopOthers() throws {
        let box = try Sandbox()
        for name in ["a", "b", "c"] { try box.temp.folder("home/" + name) }
        let items = try ["a", "b", "c"].map { try box.item($0) }
        try FileManager.default.moveItem(atPath: box.home + "/b", toPath: box.home + "/b2")
        #expect(box.cleaner.clean(items).map(\.isTrashed) == [true, false, true])
        #expect(box.journal.entries().filter { $0.event == .failed }.map(\.path) == [box.home + "/b"])
    }

    @Test func trashErrorIsReported() throws {
        let box = try Sandbox(moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) })
        try box.temp.folder("home/data")
        guard case .failed = try #require(box.cleaner.clean([try box.item("data")]).first).outcome else {
            Issue.record("Expected an error")
            return
        }
        #expect(box.exists("data"))
        #expect(box.journal.entries().first?.error != nil)
    }

    @Test func journalIsPrivateAndSurvivesBrokenLine() throws {
        let box = try Sandbox()
        try box.temp.folder("home/a")
        _ = box.cleaner.clean([try box.item("a")])
        let handle = try FileHandle(forWritingTo: box.journal.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("garbage\n".utf8))
        try handle.close()
        try box.temp.folder("home/b")
        _ = box.cleaner.clean([try box.item("b")])
        #expect(box.journal.entries().count == 4)
        let mode = try FileManager.default.attributesOfItem(atPath: box.journal.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
}

struct CleaningPolicyTests {
    private let policy = CleaningPolicy(home: "/Users/me", ownPaths: ["/Users/me/dev/Disk Management.app"])

    @Test(arguments: [
        "/", "/Users", "/Users/me", "/Users/other/file", "/Applications/A.app", "/System", "/Users/me/../other/x",
        "/Users/me/Library", "/Users/me/library/caches", "/Users/me/.SSH/id", "/Users/me/Library/Keychains/x",
        "/Users/me/Library/Mobile Documents/doc", "/Users/me/Library/Group Containers/group.com.docker/x",
        "/Users/me/dev/Disk Management.app/Contents", "/Users/me/dev", "/Users/me/code/.git/objects",
        "/System/Volumes/Data/Users/me/Documents", "/System/Volumes/Data/Users/me/.ssh/key",
    ])
    func isForbidden(path: String) {
        #expect(policy.rejection(path: path, category: .packageCache) != nil)
    }

    @Test(arguments: [
        "/Users/me/.npm", "/Users/me/Library/Caches/Arc", "/Users/me/Documents/old.zip", "/Users/me/.ssh-backup",
        "/Users/me/Library/Application Support/SomeApp", "/System/Volumes/Data/Users/me/.npm",
    ])
    func isAllowed(path: String) {
        #expect(policy.rejection(path: path, category: .unknown) == nil)
    }

    @Test(arguments: [Category.docker, .secrets, .gitHistory, .system, .applications, .trash])
    func categoryIsForbidden(category: Category) {
        #expect(policy.rejection(path: "/Users/me/x", category: category) == .protectedCategory(category))
    }
}

@MainActor
struct CleaningModelTests {
    private let model = CleaningModel(cleaner: Cleaner(
        policy: CleaningPolicy(home: "/Users/me", ownPaths: []), classifier: Classifier(home: "/Users/me"),
        journal: Journal(url: URL(filePath: "/nonexistent/journal")),
        moveToTrash: { _ in throw CocoaError(.featureUnsupported) }))

    @Test func folderAbsorbsItsContent() {
        let inner = folder("inner", id: 2, [file("f", 10, id: 3)])
        let outer = folder("outer", id: 1, [inner])
        #expect(model.items.isEmpty)
        model.select(inner, path: "/Users/me/outer/inner", category: .unknown)
        model.select(outer, path: "/Users/me/outer", category: .unknown)
        #expect(model.items.map(\.path) == ["/Users/me/outer"])
        #expect(model.totalSize == 10)
        #expect(model.hasRiskyItems)
        model.select(inner, path: "/Users/me/outer/inner", category: .unknown)
        #expect(model.items.count == 1)
        #expect(model.isInsideSelected("/Users/me/outer/inner"))
        #expect(!model.isInsideSelected("/Users/me/outer2"))
        model.deselect("/Users/me/outer")
        #expect(model.items.isEmpty)
    }

    @Test func protectedAndUnreadableCannotBeSelected() {
        let closed = ScanNode(name: "closed", id: FileID(device: 1, inode: 9), kind: .folder, allocatedSize: 0,
                              itemCount: 1, children: [], small: .init(), problem: .accessDenied)
        model.select(folder("x", id: 1, [closed]), path: "/Users/me/x", category: .unknown)
        model.select(folder("Library", id: 2), path: "/Users/me/Library", category: .appData)
        #expect(model.items.isEmpty)
    }

    @Test func removingUpdatesSizes() {
        let root = folder("/r", id: 1, small: 5, [folder("a", id: 2, [file("x", 100, id: 3), file("y", 50, id: 4)])])
        let updated = root.removing([FileID(device: 1, inode: 3)])
        #expect(updated.allocatedSize == 55)
        #expect(updated.itemCount == root.itemCount - 1)
        #expect(updated.children[0].children.map(\.name) == ["y"])
    }
}
