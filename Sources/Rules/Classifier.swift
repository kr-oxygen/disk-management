import Foundation

/// Determines a category from a path. Goes down from the disk root: a folder inherits its parent's category
/// until a more specific rule applies. Anything without a rule stays 🔴.
struct Classifier: Sendable {
    /// A place on disk and its category.
    struct Location: Sendable {
        let path: String
        let category: Category
        /// A folder like ~/Library/Caches: the system needs the folder itself, only its contents are of interest.
        let isContainer: Bool
        /// Whether a developer's project can be here. Inside apps and tool folders `node_modules`
        /// and `build` are working parts, not something that can be rebuilt.
        fileprivate let canHoldProjects: Bool

        /// Show as a whole without breaking it down: a cache, node_modules, Docker.
        var isSingleUnit: Bool {
            !isContainer && (category.risk != .keep || category == .docker)
        }
    }

    /// Names in a folder. Replaced in tests to stay off the disk.
    typealias ListNames = @Sendable (_ folder: String) -> [String]

    private let home: String
    private let listNames: ListNames
    private let exactRules: [String: Category]
    private let containers: Set<String>

    init(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        listNames: @escaping ListNames = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
    ) {
        self.home = home
        self.listNames = listNames
        var rules = Self.systemRules
        for (path, category) in Self.homeRules { rules[home + "/" + path] = category }
        rules[home] = .unknown
        exactRules = rules
        containers = Set(Self.homeContainers.map { home + "/" + $0 })
    }

    /// Category of any path.
    func location(ofFolder path: String) -> Location {
        let root = Location(path: "/", category: .system, isContainer: false, canHoldProjects: false)
        return ScanTarget.withoutDataPrefix(path)
            .split(separator: "/")
            .reduce(root) { enter($0, String($1), isFolder: true) }
    }

    func category(of path: String, isFolder: Bool) -> Category {
        let url = URL(filePath: path)
        let parent = location(ofFolder: url.deletingLastPathComponent().path)
        return enter(parent, url.lastPathComponent, isFolder: isFolder).category
    }

    /// One step down: from a folder to something inside it.
    func enter(_ parent: Location, _ name: String, isFolder: Bool) -> Location {
        let path = parent.path == "/" ? "/" + name : parent.path + "/" + name
        return Location(
            path: path,
            category: category(path: path, name: name, isFolder: isFolder, parent: parent),
            isContainer: containers.contains(path),
            canHoldProjects: path == home || parent.canHoldProjects && !Self.isToolFolder(name) && !isLibrary(path)
        )
    }

    private func category(path: String, name: String, isFolder: Bool, parent: Location) -> Category {
        if parent.category.isFinal { return parent.category }
        if let exact = exactRules[path] { return exact }
        guard isFolder else { return parent.category }
        if name == ".git" { return .gitHistory }
        return cacheCategory(path: path, name: name)
            ?? projectCategory(name: name, parent: parent)
            ?? parent.category
    }

    /// Caches inside app data.
    private func cacheCategory(path: String, name: String) -> Category? {
        if path.hasPrefix(home + "/Library/Application Support/"), Self.cacheFolderNames.contains(name) {
            return .internalCache
        }
        let isInContainer = path.hasPrefix(home + "/Library/Containers/")
            || path.hasPrefix(home + "/Library/Group Containers/")
        return isInContainer && path.hasSuffix("/Library/Caches") ? .appCache : nil
    }

    /// Folders created by build tools. The name alone is not enough: a project file must be next to it.
    private func projectCategory(name: String, parent: Location) -> Category? {
        guard parent.canHoldProjects else { return nil }
        switch name {
        case "node_modules":
            return hasFile("package.json", in: parent) ? .nodeModules : nil
        case ".next", ".nuxt", ".turbo", ".angular":
            return hasFile("package.json", in: parent) ? .buildCache : nil
        case "dist":
            return hasFile("package.json", in: parent) ? .buildOutput : nil
        case "build":
            let markers = ["package.json", "build.gradle", "build.gradle.kts"]
            return markers.contains { hasFile($0, in: parent) } ? .buildOutput : nil
        case "obj":
            return hasDotNetProject(parent) ? .buildCache : nil
        case "bin":
            return hasDotNetProject(parent) ? .buildOutput : nil
        case ".venv", "venv":
            return listNames(parent.path + "/" + name).contains("pyvenv.cfg") ? .pythonEnvironment : nil
        default:
            return nil
        }
    }

    private func hasFile(_ name: String, in folder: Location) -> Bool {
        listNames(folder.path).contains(name)
    }

    private func hasDotNetProject(_ folder: Location) -> Bool {
        listNames(folder.path).contains { $0.hasSuffix(".csproj") || $0.hasSuffix(".fsproj") || $0.hasSuffix(".vbproj") }
    }

    private static func isToolFolder(_ name: String) -> Bool {
        name.hasPrefix(".") || name.hasSuffix(".app")
    }

    private func isLibrary(_ path: String) -> Bool {
        path == home + "/Library" || path == home + "/Applications"
    }
}

// MARK: - Rule tables

private extension Classifier {
    static let systemRules: [String: Category] = [
        "/Applications": .applications,
        "/Users": .unknown,
    ]

    /// Paths relative to the home folder.
    static let homeRules: [String: Category] = [
        ".npm": .packageCache,
        ".yarn/berry/cache": .packageCache,
        ".nuget/packages": .packageCache,
        ".gradle/caches": .packageCache,
        ".gradle/wrapper/dists": .packageCache,
        "Library/Caches/Yarn": .packageCache,
        "Library/Caches/pip": .packageCache,
        "Library/Caches/Homebrew": .packageCache,
        "Library/pnpm/store": .packageCache,
        "Library/Caches/ms-playwright": .testBrowsers,
        "Library/Developer/Xcode/DerivedData": .buildCache,

        "Library/Caches": .appCache,
        ".cache": .appCache,
        "Library/Logs": .logs,
        "Downloads": .downloads,
        ".Trash": .trash,
        ".nvm/versions/node": .developerTools,
        ".vscode/extensions": .developerTools,
        ".cursor/extensions": .developerTools,
        "Library/Developer/Xcode/iOS DeviceSupport": .developerTools,

        "Library/Containers/com.docker.docker": .docker,
        ".docker": .docker,
        ".ssh": .secrets,
        ".gnupg": .secrets,
        ".aws": .secrets,
        ".azure": .secrets,
        ".kube": .secrets,
        "Library/Keychains": .secrets,
        "Documents": .personal,
        "Desktop": .personal,
        "Pictures": .personal,
        "Movies": .personal,
        "Music": .personal,
        "Library/Mobile Documents": .personal,
        "Library/CloudStorage": .personal,
        "Library/Mail": .personal,
        "Library/Messages": .personal,
        "Library": .appData,
        "Applications": .applications,
    ]

    static let homeContainers = ["Library/Caches", ".cache", "Library/Logs", "Downloads"]

    /// Cache folders in Chromium and Electron apps.
    static let cacheFolderNames: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "CacheStorage", "CachedData", "CachedExtensionVSIXs",
    ]
}
