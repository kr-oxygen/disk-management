import Foundation

/// Whether the list of files in a folder can be read.
enum DirectoryAccess {
    case allowed
    case denied
    /// Could not check, for example because there is no such folder.
    case unknown

    /// Reads names only, does not open file contents.
    static func check(_ directory: URL) -> DirectoryAccess {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            return .allowed
        } catch CocoaError.fileReadNoPermission {
            return .denied
        } catch {
            return .unknown
        }
    }
}
