import Observation

/// Where we currently are inside a scan result.
@MainActor
@Observable
final class FolderBrowser {
    static let largestFilesLimit = 100

    private(set) var result: ScanResult
    /// A closure because the title depends on the interface language, which can change.
    private let makeRootTitle: () -> String
    var rootTitle: String { makeRootTitle() }
    let deniedPaths: [String]
    /// What was found by category in the whole result, not just in the current folder.
    private(set) var categoryGroups: [CategoryGroup]
    private let classifier: Classifier

    /// Path from the root to the current folder, like breadcrumbs. Never empty.
    private(set) var folders: [ScanNode]
    private(set) var items: [FolderItem] = []
    private(set) var largestFiles: [LocatedNode] = []
    private(set) var currentCategory = Category.unknown
    /// Categories of everything currently listed. Computed in advance: rules sometimes look at the disk.
    private var categories: [FileID: Category] = [:]
    var selection: FolderItem.ID?

    init(result: ScanResult, rootTitle: @autoclosure @escaping () -> String,
         classifier: Classifier, categoryGroups: [CategoryGroup]) {
        self.result = result
        self.classifier = classifier
        self.categoryGroups = categoryGroups
        makeRootTitle = rootTitle
        deniedPaths = result.root.deniedPaths().map(ScanTarget.userFacingPath)
        folders = [result.root]
        refresh()
    }

    var current: ScanNode { folders[folders.count - 1] }
    var isAtRoot: Bool { folders.count == 1 }

    /// Enters a folder; a file is only selected.
    func open(_ node: ScanNode) {
        if node.kind == .folder, node.canOpen {
            go(to: folders + [node])
        } else {
            selection = .node(node.id)
        }
    }

    /// Goes back to a folder from the breadcrumbs.
    func goBack(toLevel level: Int) {
        go(to: Array(folders.prefix(level + 1)))
    }

    func goUp() {
        if !isAtRoot { goBack(toLevel: folders.count - 2) }
    }

    /// Goes to where an item from the largest files list is and selects it.
    func showInFolder(_ file: LocatedNode) {
        if !file.folders.isEmpty { go(to: folders + file.folders) }
        selection = .node(file.id)
    }

    /// The same for categories: their path starts at the root, not at the current folder.
    func showFromRoot(_ item: LocatedNode) {
        go(to: [result.root] + item.folders)
        // If the root itself was found, there is nothing to select inside it.
        if item.id != result.root.id { selection = .node(item.id) }
    }

    func category(of node: ScanNode) -> Category {
        categories[node.id] ?? .unknown
    }

    /// The selected item, if it is in the current folder.
    var selectedNode: ScanNode? {
        items.first { $0.id == selection }?.node
    }

    /// Full path. `subfolders` are the folders between the current one and the item itself.
    func path(of node: ScanNode, subfolders: [ScanNode] = []) -> String {
        let names = (folders + subfolders + [node]).map(\.name)
        return ScanTarget.userFacingPath(names.joined(separator: "/"))
    }

    /// Full path of an item from the categories: those are counted from the root.
    func pathFromRoot(_ item: LocatedNode) -> String {
        let names = ([result.root] + item.folders + [item.node]).map(\.name)
        return ScanTarget.userFacingPath(names.joined(separator: "/"))
    }

    /// Removes from the result what is no longer on disk, to avoid scanning again.
    func remove(_ ids: Set<FileID>) async {
        guard !ids.isEmpty else { return }
        let root = result.root.removing(ids)
        result.root = root

        // Stay in the same folder or, if it was deleted, in the nearest one that is left.
        var newFolders = [root]
        for folder in folders.dropFirst() {
            guard let same = newFolders.last?.children.first(where: { $0.id == folder.id }) else { break }
            newFolders.append(same)
        }
        go(to: newFolders)

        let classifier = classifier
        categoryGroups = await Task.detached { classifier.report(for: root) }.value
    }

    private func go(to newFolders: [ScanNode]) {
        folders = newFolders
        selection = nil
        refresh()
    }

    private func refresh() {
        items = current.items()
        largestFiles = current.largestFiles(limit: Self.largestFilesLimit)

        let location = classifier.location(ofFolder: folders.map(\.name).joined(separator: "/"))
        currentCategory = location.category
        categories = [:]
        for node in current.children {
            categories[node.id] = classifier.enter(location, node.name, isFolder: node.kind == .folder).category
        }
        for file in largestFiles {
            let folder = file.folders.reduce(location) { classifier.enter($0, $1.name, isFolder: true) }
            categories[file.id] = classifier.enter(folder, file.node.name, isFolder: false).category
        }
    }
}
