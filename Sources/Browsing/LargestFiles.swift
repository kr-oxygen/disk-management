/// A file or folder and the way to it.
struct LocatedNode: Identifiable, Sendable {
    let node: ScanNode
    /// The folders leading to it, without the starting one. Empty if it is directly inside.
    let folders: [ScanNode]

    var id: FileID { node.id }
}

extension ScanNode {
    /// The largest files at any depth.
    func largestFiles(limit: Int) -> [LocatedNode] {
        var found: [LocatedNode] = []
        collectLargest(limit: limit, folders: [], into: &found)
        return found
    }

    private func collectLargest(limit: Int, folders: [ScanNode], into found: inout [LocatedNode]) {
        for child in children {
            // A file is never larger than its folder, and children are sorted: nothing larger can follow.
            if found.count == limit, let last = found.last, child.allocatedSize <= last.node.allocatedSize { return }

            switch child.kind {
            case .folder:
                child.collectLargest(limit: limit, folders: folders + [child], into: &found)
            case .file:
                let index = found.firstIndex { $0.node.allocatedSize < child.allocatedSize } ?? found.endIndex
                found.insert(LocatedNode(node: child, folders: folders), at: index)
                if found.count > limit { found.removeLast() }
            }
        }
    }

    /// Finds an item by its path from this folder. nil if it is missing or went into “Other”.
    func locate(_ path: String) -> LocatedNode? {
        var folders: [ScanNode] = []
        var current = self
        for name in path.split(separator: "/") {
            guard let next = current.children.first(where: { $0.name == name }) else { return nil }
            if current.id != id { folders.append(current) }
            current = next
        }
        return LocatedNode(node: current, folders: folders)
    }
}
