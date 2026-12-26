import Observation

/// What the user has selected for deletion. Nothing gets here on its own.
@MainActor
@Observable
final class CleaningModel {
    private let cleaner: Cleaner

    /// Largest first.
    private(set) var items: [CleaningItem] = []
    private(set) var isCleaning = false
    /// Outcome of the last deletion.
    var results: [CleaningResult] = []

    init(cleaner: Cleaner = Cleaner()) {
        self.cleaner = cleaner
    }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var hasRiskyItems: Bool { items.contains { $0.category.risk == .keep } }

    func isSelected(_ path: String) -> Bool {
        items.contains { $0.path == path }
    }

    /// The folder containing this is selected.
    func isInsideSelected(_ path: String) -> Bool {
        items.contains { path.hasPrefix($0.path + "/") }
    }

    /// Why this cannot be selected. nil means it can.
    func rejection(_ node: ScanNode, path: String, category: Category) -> Rejection? {
        if let rejection = cleaner.policy.rejection(path: path, category: category) { return rejection }
        // We do not know what is inside, so we cannot honestly show what would be deleted.
        return node.hasUnreadablePart ? .hasUnreadablePart : nil
    }

    func select(_ node: ScanNode, path: String, category: Category) {
        guard !isCleaning, !isSelected(path), !isInsideSelected(path),
              rejection(node, path: path, category: category) == nil else { return }
        // A folder includes its contents, so items selected inside it are not kept separately.
        items.removeAll { $0.path.hasPrefix(path + "/") }
        items.append(CleaningItem(
            path: path, id: node.id, isFolder: node.kind == .folder, size: node.allocatedSize, category: category))
        items.sort { $0.size > $1.size }
    }

    func deselect(_ path: String) {
        guard !isCleaning else { return }
        items.removeAll { $0.path == path }
    }

    func deselectAll() {
        guard !isCleaning else { return }
        items = []
    }

    /// Moves the selection to the Trash. Returns what is no longer in its original place.
    func clean() async -> Set<FileID> {
        guard !isCleaning, !items.isEmpty else { return [] }
        isCleaning = true
        let cleaner = cleaner
        let selected = items
        results = await Task.detached { cleaner.clean(selected) }.value
        items = []
        isCleaning = false
        return Set(results.filter(\.isTrashed).map(\.id))
    }
}
