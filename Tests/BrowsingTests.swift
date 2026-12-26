import Testing

/// Builds a tree in memory, without the disk.
func file(_ name: String, _ size: Int64, id: UInt64) -> ScanNode {
    ScanNode(name: name, id: FileID(device: 1, inode: id), kind: .file, allocatedSize: size,
             itemCount: 1, children: [], small: .init(), problem: nil)
}

func folder(_ name: String, id: UInt64, small: Int64 = 0, _ children: [ScanNode] = []) -> ScanNode {
    let smallCount = small > 0 ? 1 : 0
    return ScanNode(
        name: name, id: FileID(device: 1, inode: id), kind: .folder,
        allocatedSize: children.reduce(small) { $0 + $1.allocatedSize },
        itemCount: children.reduce(1 + smallCount) { $0 + $1.itemCount },
        children: children.sorted { $0.allocatedSize > $1.allocatedSize },
        small: .init(itemCount: smallCount, allocatedSize: small), problem: nil)
}

private let sampleRoot = folder("/root", id: 1, small: 5, [
    folder("a", id: 2, [
        folder("deep", id: 3, [file("huge", 500, id: 4)]),
        file("medium", 50, id: 5),
    ]),
    file("large", 100, id: 6),
    file("tiny", 10, id: 7),
])

struct FolderItemTests {
    @Test func limitKeepsTotalSize() {
        let items = sampleRoot.items(limit: 1)
        #expect(items.map(\.title) == ["a", "Other (3)"])
        #expect(items.reduce(0) { $0 + $1.size } == sampleRoot.allocatedSize)
    }

    @Test func largestFilesAreFoundAtAnyDepth() {
        #expect(sampleRoot.largestFiles(limit: 3).map(\.node.name) == ["huge", "large", "medium"])
        #expect(sampleRoot.largestFiles(limit: 1).first?.folders.map(\.name) == ["a", "deep"])
        #expect(sampleRoot.largestFiles(limit: 100).count == 4)
    }
}

@MainActor
struct FolderBrowserTests {
    private let browser = FolderBrowser(
        result: ScanResult(root: sampleRoot, deniedCount: 0, failedCount: 0, duration: .zero), rootTitle: "Test",
        classifier: Classifier(home: "/home", listNames: { _ in [] }), categoryGroups: [])

    @Test func opensFoldersAndGoesBack() throws {
        let a = try #require(browser.items.first?.node)
        browser.open(a)
        #expect(browser.items.map(\.title) == ["deep", "medium"])
        let deep = try #require(browser.items.first?.node)
        #expect(browser.path(of: deep) == "/root/a/deep")
        browser.open(deep)
        browser.goBack(toLevel: 0)
        #expect(browser.isAtRoot)
        browser.goUp()
        #expect(browser.folders.count == 1)
    }

    @Test func openingFileOnlySelectsIt() throws {
        let large = try #require(browser.items[1].node)
        browser.open(large)
        #expect(browser.isAtRoot)
        #expect(browser.selection == .node(large.id))
    }

    @Test func largeFileIsShownInItsFolder() throws {
        let huge = try #require(browser.largestFiles.first)
        #expect(browser.path(of: huge.node, subfolders: huge.folders) == "/root/a/deep/huge")
        browser.showInFolder(huge)
        #expect(browser.folders.map(\.name) == ["/root", "a", "deep"])
        #expect(browser.selection == .node(huge.id))
    }
}
