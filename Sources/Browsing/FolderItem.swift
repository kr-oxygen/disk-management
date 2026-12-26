/// A list row or a treemap rectangle.
struct FolderItem: Identifiable {
    enum ID: Hashable {
        case node(FileID)
        case rest
    }

    enum Content {
        case node(ScanNode)
        /// Everything that is not shown separately.
        case rest(itemCount: Int)
    }

    let content: Content
    let size: Int64

    var id: ID {
        switch content {
        case .node(let node): .node(node.id)
        case .rest: .rest
        }
    }

    var node: ScanNode? {
        if case .node(let node) = content { return node }
        return nil
    }

    var title: String {
        switch content {
        case .node(let node): node.name
        case .rest(let count): tr("Other (\(count))", "Остальное (\(count))")
        }
    }
}

extension ScanNode {
    /// Whether there is anything to show inside.
    var canOpen: Bool { !children.isEmpty || small.itemCount > 0 }

    /// Folder contents, largest first. Everything beyond `limit` joins the small items in “Other”,
    /// so the total size does not change.
    func items(limit: Int = .max) -> [FolderItem] {
        var items = children.prefix(limit).map { FolderItem(content: .node($0), size: $0.allocatedSize) }
        var rest = small
        for node in children.dropFirst(limit) {
            rest.itemCount += node.itemCount
            rest.allocatedSize += node.allocatedSize
        }
        if rest.itemCount > 0 {
            items.append(FolderItem(content: .rest(itemCount: rest.itemCount), size: rest.allocatedSize))
        }
        return items.sorted { $0.size > $1.size }
    }
}
