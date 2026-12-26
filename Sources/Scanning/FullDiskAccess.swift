import Foundation

/// Full Disk Access. macOS does not report it directly,
/// so we try to open a folder that is closed without this permission.
enum FullDiskAccess {
    static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )

    static func check() -> DirectoryAccess {
        // It has to be the system folder: not every macOS version has one in the home folder.
        let protectedFolder = URL(filePath: "/Library/Application Support/com.apple.TCC")
        return DirectoryAccess.check(protectedFolder)
    }
}
