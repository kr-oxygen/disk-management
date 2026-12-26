import Foundation
import Testing

struct FolderScannerTests {
    /// Independent check: how much space the system's `du` counts.
    private func sizeFromDu(_ folder: URL) throws -> Int64 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/du")
        process.arguments = ["-skx", folder.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let kilobytes = try #require(text.split(separator: "\t").first.flatMap { Int64($0) })
        return kilobytes * 1024
    }

    @Test func totalMatchesDu() throws {
        let temp = try TemporaryFolder()
        try temp.folder("a/b/c")
        try temp.file("a/big", size: 3_000_000)
        try temp.file("a/b/c/medium", size: 700_000)
        for index in 0..<50 { try temp.file("a/b/small-\(index)", size: 5_000) }

        let result = try FolderScanner.scan(temp.url)
        #expect(result.root.allocatedSize == (try sizeFromDu(temp.url)))
        // The folder itself, a, b, c, big, medium and 50 small ones.
        #expect(result.root.itemCount == 56)
    }

    @Test func sparseFileCountsOnlyUsedSpace() throws {
        let temp = try TemporaryFolder()
        let url = try temp.file("sparse", size: 10_000)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 5_000_000_000)
        try handle.close()

        let result = try FolderScanner.scan(temp.url)
        #expect(result.root.allocatedSize < 1_000_000)
        #expect(result.root.allocatedSize == (try sizeFromDu(temp.url)))
    }

    @Test func hardLinksAreCountedOnce() throws {
        let temp = try TemporaryFolder()
        try temp.folder("other")
        let original = try temp.file("original", size: 2_000_000)
        try FileManager.default.linkItem(at: original, to: temp.url.appending(path: "other/link"))

        let result = try FolderScanner.scan(temp.url)
        #expect(result.root.allocatedSize < 3_000_000)
        #expect(result.root.allocatedSize == (try sizeFromDu(temp.url)))
    }

    @Test func symbolicLinksAreNotFollowed() throws {
        let outside = try TemporaryFolder()
        try outside.file("big", size: 3_000_000)
        let temp = try TemporaryFolder()
        try FileManager.default.createSymbolicLink(
            at: temp.url.appending(path: "folder-link"), withDestinationURL: outside.url)
        // A link to itself must not make the walk loop.
        try FileManager.default.createSymbolicLink(
            at: temp.url.appending(path: "loop"), withDestinationURL: temp.url)

        let result = try FolderScanner.scan(temp.url)
        #expect(result.root.allocatedSize < 1_000_000)
        #expect(result.root.itemCount == 3)
    }

    @Test func deniedFolderIsReported() throws {
        let temp = try TemporaryFolder()
        let closed = try temp.folder("outer/closed")
        try temp.setPermissions(0o000, closed)
        defer { try? temp.setPermissions(0o700, closed) }

        let result = try FolderScanner.scan(temp.url)
        let outer = try #require(result.root.children.first)
        #expect(result.deniedCount == 1)
        #expect(outer.name == "outer")
        #expect(outer.children.first?.name == "closed")
        #expect(outer.children.first?.problem == .accessDenied)
        #expect(result.root.deniedPaths() == [temp.url.path + "/outer/closed"])
    }

    @Test func smallItemsAreSummarised() throws {
        let temp = try TemporaryFolder()
        try temp.folder("tiny")
        try temp.file("tiny/file", size: 1_000)
        try temp.file("small", size: 1_000)
        try temp.file("big", size: 2_000_000)
        try temp.file("bigger", size: 4_000_000)

        let root = try FolderScanner.scan(temp.url).root
        #expect(root.children.map(\.name) == ["bigger", "big"])
        #expect(root.small.itemCount == 3)
        #expect(root.small.allocatedSize > 0)
    }

    @Test func deepFoldersAreScanned() throws {
        let temp = try TemporaryFolder()
        let path = Array(repeating: "d", count: 400).joined(separator: "/")
        try temp.folder(path)
        try temp.file(path + "/big", size: 2_000_000)

        let result = try FolderScanner.scan(temp.url)
        #expect(result.root.allocatedSize == (try sizeFromDu(temp.url)))
        #expect(result.root.itemCount == 402)
        #expect(result.failedCount == 0)
    }

    /// Many folders of different depth: the threads must assemble the tree without losses.
    @Test(arguments: [1, 3, 8])
    func wideTreeMatchesDu(threadCount: Int) throws {
        let temp = try TemporaryFolder()
        for a in 0..<12 {
            for b in 0..<12 {
                try temp.folder("\(a)/\(b)/x/y")
                try temp.file("\(a)/\(b)/x/y/file", size: 5_000 * (b + 1))
            }
            try temp.file("\(a)/big", size: 1_500_000)
        }
        let result = try FolderScanner.scan(temp.url, threadCount: threadCount)
        #expect(result.root.allocatedSize == (try sizeFromDu(temp.url)))
        #expect(result.root.itemCount == 1 + 12 + 12 * 12 * 4 + 12)
        #expect(result.root.children.count == 12)
    }

    /// The space of a shared file always goes to the same folder, however the threads run.
    @Test func hardLinksAreAttributedTheSameWay() throws {
        let temp = try TemporaryFolder()
        for name in ["c", "a", "b"] { try temp.folder(name + "/deep") }
        for index in 0..<20 {
            let original = try temp.file("c/deep/\(index)", size: 200_000)
            for name in ["a", "b"] {
                try FileManager.default.linkItem(at: original, to: temp.url.appending(path: "\(name)/deep/\(index)"))
            }
        }
        for _ in 0..<20 {
            let root = try FolderScanner.scan(temp.url).root
            #expect(root.children.map(\.name) == ["a"])
            #expect(root.allocatedSize == (try sizeFromDu(temp.url)))
        }
    }

    @Test func missingFolderThrows() throws {
        let missing = try TemporaryFolder().url.appending(path: "missing")
        #expect(throws: POSIXError.self) { try FolderScanner.scan(missing) }
    }

    @Test func cancellationStopsScan() async throws {
        let temp = try TemporaryFolder()
        for index in 0..<20 { try temp.folder("folder-\(index)") }

        let task = Task.detached {
            // Cancel midway: after the first progress message.
            try FolderScanner.scan(temp.url) { progress in
                #expect(progress.itemCount < 21)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func sizeIsFormattedInDecimalUnits() {
        let text = Int64(51_400_000_000).formattedSize.replacingOccurrences(of: "\u{00A0}", with: " ")
        #expect(text == "51.4 GB")
    }
}
