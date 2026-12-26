/// What has changed in one place.
struct SizeChange: Identifiable, Equatable, Sendable {
    /// Path from the scan root.
    let path: String
    let isFolder: Bool
    /// nil means it did not exist then or was smaller than 20 MB.
    let oldSize: Int64?
    /// nil means it does not exist now or is smaller than 20 MB.
    let newSize: Int64?
    let delta: Int64
    /// Some changes inside this folder are shown as separate rows, and this is the remainder.
    let isRemainder: Bool
    let category: Category

    var id: String { path }
}

extension Snapshot {
    /// Small fluctuations are not shown.
    static let minimumChange: Int64 = 50_000_000

    /// Changes since `old`, largest first. Shows the deepest place where they happened:
    /// not “Library has grown” but “this app's cache has grown”. Rows do not overlap and can be added up.
    func changes(since old: Snapshot, classifier: Classifier) -> [SizeChange] {
        var children: [String: Set<String>] = [:]
        for path in Set(folders.keys).union(old.folders.keys).union(files.keys).union(old.files.keys) where !path.isEmpty {
            children[Self.parent(of: path), default: []].insert(path)
        }
        var result: [SizeChange] = []

        /// Returns how many bytes of change are already covered by rows.
        func visit(_ path: String, _ location: Classifier.Location, isFolder: Bool) -> Int64 {
            let oldSize = isFolder ? old.folders[path] : old.files[path]
            let newSize = isFolder ? folders[path] : files[path]
            let delta = (newSize ?? 0) - (oldSize ?? 0)

            var shown: Int64 = 0
            // Anything that appeared or disappeared as a whole, a cache or node_modules is not broken down.
            if isFolder, oldSize != nil, newSize != nil, !location.isSingleUnit {
                for child in children[path, default: []].sorted() {
                    let isChildFolder = folders[child] != nil || old.folders[child] != nil
                    let name = String(child.dropFirst(path.isEmpty ? 0 : path.count + 1))
                    shown += visit(child, classifier.enter(location, name, isFolder: isChildFolder), isFolder: isChildFolder)
                }
            }
            let rest = delta - shown
            guard abs(rest) >= Self.minimumChange else { return shown }
            result.append(SizeChange(
                path: path, isFolder: isFolder, oldSize: oldSize, newSize: newSize, delta: rest,
                isRemainder: shown != 0, category: location.category))
            return delta
        }
        _ = visit("", classifier.location(ofFolder: rootPath), isFolder: true)
        return result.sorted { (abs($1.delta), $0.path) < (abs($0.delta), $1.path) }
    }

    private static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}
