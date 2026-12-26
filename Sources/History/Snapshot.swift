import Foundation

/// Sizes of folders and files at the time of a scan. Small items are left out to keep snapshots compact.
struct Snapshot: Codable, Equatable, Sendable {
    static let minimumSize: Int64 = 20_000_000

    let date: Date
    let rootPath: String
    let totalSize: Int64
    /// Whether there was Full Disk Access. Without it some folders are invisible, so compare with care.
    let hasFullAccess: Bool
    /// Path from the scan root → size. The root itself has an empty path.
    let folders: [String: Int64]
    let files: [String: Int64]
}

extension Snapshot {
    init(root: ScanNode, date: Date, hasFullAccess: Bool) {
        var folders = ["": root.allocatedSize]
        var files: [String: Int64] = [:]

        func visit(_ node: ScanNode, path: String) {
            // Children are sorted by size, so we can stop at the first small one.
            for child in node.children.prefix(while: { $0.allocatedSize >= Self.minimumSize }) {
                let childPath = path.isEmpty ? child.name : path + "/" + child.name
                switch child.kind {
                case .folder:
                    folders[childPath] = child.allocatedSize
                    visit(child, path: childPath)
                case .file:
                    files[childPath] = child.allocatedSize
                }
            }
        }
        visit(root, path: "")
        self.init(date: date, rootPath: root.name, totalSize: root.allocatedSize, hasFullAccess: hasFullAccess,
                  folders: folders, files: files)
    }
}
