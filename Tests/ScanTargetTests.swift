import Foundation
import Testing

struct ScanTargetTests {
    @Test(arguments: ["/", "/System/Volumes/Data"])
    func diskRootMeansWholeDisk(path: String) {
        let target = ScanTarget(chosenFolder: URL(filePath: path))
        #expect(target == .wholeDisk)
        // Not `/`: user folders would be counted twice.
        #expect(target.url.path == "/System/Volumes/Data")
    }

    @Test func dataVolumePrefixIsHidden() {
        #expect(ScanTarget.userFacingPath("/System/Volumes/Data/Users") == "/Users")
        #expect(ScanTarget.userFacingPath("/Users/Shared") == "/Users/Shared")
        let missing = "/System/Volumes/Data/no-such-folder"
        #expect(ScanTarget.userFacingPath(missing) == missing)
    }

    @Test func ordinaryFolderStaysAsIs() {
        let url = URL(filePath: "/Users/Shared")
        #expect(ScanTarget(chosenFolder: url) == .folder(url))
    }
}
