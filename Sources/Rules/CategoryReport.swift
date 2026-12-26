/// Everything found in one category.
struct CategoryGroup: Identifiable, Sendable {
    let category: Category
    /// Largest first.
    let items: [LocatedNode]
    let totalSize: Int64

    var id: String { category.id }
}

extension Classifier {
    /// Collects everything in the tree that can be cleaned, plus Docker because it is usually large.
    /// Each item is reported once, so the totals do not overlap.
    func report(for root: ScanNode) -> [CategoryGroup] {
        var found: [String: (category: Category, items: [LocatedNode])] = [:]

        func visit(_ node: ScanNode, _ location: Location, folders: [ScanNode]) {
            // For example, the Trash without access: there is nothing to offer.
            guard node.allocatedSize > 0 else { return }
            let category = location.category
            if location.isSingleUnit {
                found[category.id, default: (category, [])].items.append(LocatedNode(node: node, folders: folders))
                return
            }
            // The root is not part of the path: it is open to begin with.
            let childFolders = node.id == root.id ? [] : folders + [node]
            for child in node.children {
                visit(child, enter(location, child.name, isFolder: child.kind == .folder), folders: childFolders)
            }
        }
        visit(root, location(ofFolder: root.name), folders: [])

        return found.values
            .map { group in
                CategoryGroup(
                    category: group.category,
                    items: group.items.sorted { $0.node.allocatedSize > $1.node.allocatedSize },
                    totalSize: group.items.reduce(0) { $0 + $1.node.allocatedSize })
            }
            .sorted { ($0.category.risk, -$0.totalSize) < ($1.category.risk, -$1.totalSize) }
    }
}
