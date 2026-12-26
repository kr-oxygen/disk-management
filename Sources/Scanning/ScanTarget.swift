import Foundation

/// What to scan.
enum ScanTarget: Equatable, Sendable {
    case home
    case wholeDisk
    case folder(URL)

    /// The volume with all user data and apps. `/` itself must not be scanned: the same folders are visible
    /// there twice, as `/Users` and `/System/Volumes/Data/Users`, with the same volume number.
    private static let dataVolume = URL(filePath: "/System/Volumes/Data")

    /// A folder chosen by hand. `/` means the whole disk.
    init(chosenFolder: URL) {
        // If a link was chosen, use the real folder: the risk category depends on the path.
        let folder = chosenFolder.resolvingSymlinksInPath()
        let isDisk = folder.path == "/" || folder.path == Self.dataVolume.path
        self = isDisk ? .wholeDisk : .folder(folder)
    }

    var url: URL {
        switch self {
        case .home: FileManager.default.homeDirectoryForCurrentUser
        case .wholeDisk: Self.dataVolume
        case .folder(let url): url
        }
    }

    /// `/System/Volumes/Data/Users/…` → `/Users/…`: a more familiar path to the same folder.
    /// If the short path leads to a different item, the full one is kept.
    static func userFacingPath(_ path: String) -> String {
        let short = withoutDataPrefix(path)
        guard short != path, short != "/" else { return path }
        var full = stat(), other = stat()
        guard lstat(path, &full) == 0, lstat(short, &other) == 0,
              full.st_dev == other.st_dev, full.st_ino == other.st_ino else { return path }
        return short
    }

    /// Simply removes `/System/Volumes/Data` from the start of a path without looking at the disk.
    static func withoutDataPrefix(_ path: String) -> String {
        if path == dataVolume.path { return "/" }
        let prefix = dataVolume.path + "/"
        return path.hasPrefix(prefix) ? "/" + path.dropFirst(prefix.count) : path
    }

    var title: String {
        switch self {
        case .home: tr("Home folder", "Домашняя папка")
        case .wholeDisk: tr("Whole disk", "Весь диск")
        case .folder(let url): url.path
        }
    }
}
