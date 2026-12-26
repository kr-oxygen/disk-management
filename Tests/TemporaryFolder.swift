import Foundation

/// A temporary folder for a test. No need to delete it: the system cleans the temporary folder.
struct TemporaryFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "DiskManagementTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let result = url.appending(path: path)
        try FileManager.default.createDirectory(at: result, withIntermediateDirectories: true)
        return result
    }

    /// The data is random so that the file system definitely allocates space for it.
    @discardableResult
    func file(_ path: String, size: Int) throws -> URL {
        let result = url.appending(path: path)
        var bytes = [UInt8](repeating: 0, count: size)
        arc4random_buf(&bytes, size)
        try Data(bytes).write(to: result)
        return result
    }

    func setPermissions(_ mode: Int, _ target: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path)
    }
}
