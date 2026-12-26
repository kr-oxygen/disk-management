import CryptoKit
import Foundation

/// A snapshot stored on disk.
struct SavedSnapshot: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date

    var id: URL { url }
}

/// Keeps snapshots in the app's folder. Only adds new ones, never deletes or changes old ones.
struct SnapshotStore: Sendable {
    static let defaultFolder = URL.applicationSupportDirectory.appending(path: "Disk Management/snapshots")

    let folder: URL

    init(folder: URL = SnapshotStore.defaultFolder) {
        self.folder = folder
    }

    func save(_ snapshot: Snapshot) throws {
        let target = folder(for: snapshot.rootPath)
        // 0o700: snapshots reveal folder names, so only the owner has access.
        try FileManager.default.createDirectory(
            at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let name = String(Int(snapshot.date.timeIntervalSince1970 * 1000))
        try encoder.encode(snapshot).write(to: target.appending(path: name + ".plist"), options: .withoutOverwriting)
    }

    /// Snapshots of the same location, newest first.
    func list(rootPath: String) -> [SavedSnapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder(for: rootPath), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard url.pathExtension == "plist",
                  let milliseconds = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            return SavedSnapshot(url: url, date: Date(timeIntervalSince1970: milliseconds / 1000))
        }.sorted { $0.date > $1.date }
    }

    func load(_ saved: SavedSnapshot) throws -> Snapshot {
        try PropertyListDecoder().decode(Snapshot.self, from: Data(contentsOf: saved.url))
    }

    /// Each scanned location has its own folder. Its name is a hash because the path itself contains “/”.
    private func folder(for rootPath: String) -> URL {
        let hash = SHA256.hash(data: Data(rootPath.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: hash)
    }
}
