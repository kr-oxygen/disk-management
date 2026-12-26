import Foundation

/// An item's number on disk. Unlike a path, it does not change when the item is renamed,
/// and all hard links to one file share it.
struct FileID: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t
}

/// A folder or a large file in a scan result.
/// Small items do not get their own nodes; they are summed up in the parent folder's `small`.
struct ScanNode: Sendable {
    enum Kind: Sendable {
        case folder
        case file
    }

    /// Why a folder's contents were not counted, or not completely.
    enum Problem: Equatable, Sendable {
        case accessDenied
        /// Another volume is mounted here; we do not go into it.
        case otherVolume
        /// The contents are only in iCloud, not on the disk.
        case notDownloaded
        /// Another error, with its errno code.
        case failed(code: Int32)
    }

    /// Summary of small files and folders.
    struct Small: Equatable, Sendable {
        var itemCount = 0
        var allocatedSize: Int64 = 0
    }

    /// The name or, for the root, the full path.
    let name: String
    let id: FileID
    let kind: Kind
    /// Space actually used, including all contents, in bytes.
    let allocatedSize: Int64
    /// Number of files and folders here, including the item itself.
    let itemCount: Int
    /// Sorted by size, largest first.
    let children: [ScanNode]
    let small: Small
    let problem: Problem?
    /// Whether there is anything here or deeper that we could not read.
    let hasUnreadablePart: Bool

    init(
        name: String, id: FileID, kind: Kind, allocatedSize: Int64, itemCount: Int,
        children: [ScanNode], small: Small, problem: Problem?
    ) {
        self.name = name
        self.id = id
        self.kind = kind
        self.allocatedSize = allocatedSize
        self.itemCount = itemCount
        self.children = children
        self.small = small
        self.problem = problem
        hasUnreadablePart = problem != nil || children.contains { $0.hasUnreadablePart }
    }

    /// The same tree without the given items, with sizes recalculated.
    func removing(_ ids: Set<FileID>) -> ScanNode {
        var newChildren: [ScanNode] = []
        var size = allocatedSize
        var count = itemCount
        for child in children {
            let newChild = ids.contains(child.id) ? nil : child.removing(ids)
            size -= child.allocatedSize - (newChild?.allocatedSize ?? 0)
            count -= child.itemCount - (newChild?.itemCount ?? 0)
            if let newChild { newChildren.append(newChild) }
        }
        return ScanNode(
            name: name, id: id, kind: kind, allocatedSize: size, itemCount: count,
            children: newChildren.sorted { $0.allocatedSize > $1.allocatedSize }, small: small, problem: problem)
    }

    /// Paths of folders that could not be opened because of permissions. Call on the root: its name is the full path.
    func deniedPaths() -> [String] {
        if problem == .accessDenied { return [name] }
        // flatMap is the same as SelectMany in C#.
        return children.flatMap { child in
            child.deniedPaths().map { name + "/" + $0 }
        }
    }
}

struct ScanProgress: Sendable {
    var itemCount = 0
    var allocatedSize: Int64 = 0
    var currentPath = ""
}

struct ScanResult: Sendable {
    var root: ScanNode
    /// How many folders are closed to us.
    let deniedCount: Int
    /// How many items could not be read for other reasons.
    let failedCount: Int
    let duration: Duration
    /// Whole disk only: space that the system reports as used but we did not find.
    var unaccountedSize: Int64?
}
