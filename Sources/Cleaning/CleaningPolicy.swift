import Foundation

/// What must never be deleted, whatever the user selects. Looks only at the path and category, not at the disk.
struct CleaningPolicy: Sendable {
    private let home: [String]
    private let protectedFolders: [[String]]
    private let protectedTrees: [[String]]

    /// `ownPaths` are the app's own folders: the app itself and the log.
    init(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        ownPaths: [String] = [Bundle.main.bundlePath, Journal.defaultURL.deletingLastPathComponent().path]
    ) {
        let homeParts = Self.parts(home)
        self.home = homeParts
        protectedFolders = Self.folders.map { homeParts + Self.parts($0) }
        protectedTrees = Self.trees.map { homeParts + Self.parts($0) } + ownPaths.map(Self.parts)
    }

    func rejection(path: String, category: Category) -> Rejection? {
        let path = Self.parts(ScanTarget.withoutDataPrefix(path))
        if path.contains("..") || path.contains(".") { return .pathHasLink }
        guard path.count > home.count, path.starts(with: home) else { return .outsideHome }

        if Self.forbiddenCategories.contains(category.id) { return .protectedCategory(category) }
        if path.contains(where: { name in Self.forbiddenSuffixes.contains { name.hasSuffix($0) } }) { return .protected }
        if protectedFolders.contains(path) || protectedTrees.contains(where: { path.starts(with: $0) }) {
            return .protected
        }
        if (protectedFolders + protectedTrees).contains(where: { $0.starts(with: path) }) { return .containsProtected }
        return nil
    }

    /// Compared part by part, so that `.ssh-old` is not taken to be inside `.ssh`,
    /// and ignoring case: to a macOS disk `Library` and `library` are the same folder.
    private static func parts(_ path: String) -> [String] {
        path.split(separator: "/").map { $0.lowercased() }
    }

    private static let forbiddenCategories: Set<String> = Set(
        [Category.docker, .secrets, .gitHistory, .system, .applications, .trash].map(\.id))

    /// The Photos library and Git history: neither whole nor in part.
    private static let forbiddenSuffixes = [".photoslibrary", ".git"]

    /// The folders themselves cannot be deleted, their contents can.
    private static let folders = [
        "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public",
        "Library", "Library/Application Support", "Library/Caches", "Library/Containers",
        "Library/Group Containers", "Library/Logs", "Library/Preferences", ".cache",
    ]

    /// Neither these folders nor anything inside them can be deleted.
    private static let trees = [
        ".Trash", ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker",
        "Library/Containers/com.docker.docker", "Library/Group Containers/group.com.docker",
        "Library/Keychains", "Library/Accounts", "Library/Mail", "Library/Messages", "Library/Calendars",
        "Library/Safari", "Library/Photos",
        // Deleting from here would spread to all devices.
        "Library/Mobile Documents", "Library/CloudStorage",
    ]
}
