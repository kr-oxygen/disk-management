import Foundation
import Testing

struct DirectoryAccessTests {
    @Test func readableFolderIsAllowed() throws {
        #expect(DirectoryAccess.check(try TemporaryFolder().url) == .allowed)
    }

    @Test func closedFolderIsDenied() throws {
        let temp = try TemporaryFolder()
        let folder = try temp.folder("closed")
        try temp.setPermissions(0o000, folder)
        // defer runs when leaving the function, like finally.
        defer { try? temp.setPermissions(0o700, folder) }
        #expect(DirectoryAccess.check(folder) == .denied)
    }

    @Test func missingFolderIsUnknown() throws {
        let missing = try TemporaryFolder().url.appending(path: "missing")
        #expect(DirectoryAccess.check(missing) == .unknown)
    }
}
