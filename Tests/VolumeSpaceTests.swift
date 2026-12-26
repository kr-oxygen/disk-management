import Foundation
import Testing

struct VolumeSpaceTests {
    @Test func usedSpaceIsWithinCapacity() throws {
        let url = FileManager.default.temporaryDirectory
        let used = try #require(VolumeSpace.used(at: url))
        let capacity = try #require(url.resourceValues(forKeys: [.volumeTotalCapacityKey]).volumeTotalCapacity)
        #expect(used > 0)
        #expect(used < Int64(capacity))
    }

    @Test func missingFolderGivesNil() throws {
        #expect(VolumeSpace.used(at: try TemporaryFolder().url.appending(path: "missing")) == nil)
    }
}
