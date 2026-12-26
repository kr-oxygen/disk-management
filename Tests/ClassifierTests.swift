import Testing

struct ClassifierTests {
    /// A fake disk: which names are in which folders.
    private static let disk: [String: [String]] = [
        "/Users/me/code/web": ["package.json", "node_modules", "dist", ".next"],
        "/Users/me/code/api": ["Api.csproj", "bin", "obj"],
        "/Users/me/code/py/venv": ["pyvenv.cfg", "lib"],
        "/Users/me/code/scripts": ["bin", "build", "dist", "obj", "node_modules", "venv"],
        "/Users/me/.vscode/extensions/ext": ["package.json", "node_modules", "dist"],
        "/Users/me/.nvm/versions/node/v22/lib": ["package.json", "node_modules"],
        "/Users/me/.config/tool": ["package.json", "node_modules"],
        "/Users/me/Library/Application Support/App": ["package.json", "node_modules"],
        "/Users/me/tools/Some.app/Contents": ["package.json", "node_modules"],
        "/Applications/Some.app/Contents": ["package.json", "node_modules"],
        "/Users/other/web": ["package.json", "node_modules"],
    ]

    private let classifier = Classifier(home: "/Users/me", listNames: { disk[$0] ?? [] })

    private func category(_ path: String) -> Category {
        classifier.location(ofFolder: path).category
    }

    @Test(arguments: [
        ("/Users/me/.npm/_cacache", Category.packageCache),
        ("/Users/me/.nuget/packages", .packageCache),
        ("/Users/me/.gradle/caches/8.0", .packageCache),
        ("/Users/me/Library/Caches/Yarn/v6", .packageCache),
        ("/Users/me/Library/Caches/ms-playwright", .testBrowsers),
        ("/Users/me/code/web/node_modules/react", .nodeModules),
        ("/Users/me/code/web/.next", .buildCache),
        ("/Users/me/code/api/obj", .buildCache),
    ])
    func restorableIsSafe(path: String, expected: Category) {
        #expect(category(path) == expected)
        #expect(category(path).risk == .safe)
    }

    @Test(arguments: [
        ("/Users/me/Library/Caches", Category.appCache),
        ("/Users/me/Library/Caches/Arc/User Data", .appCache),
        ("/Users/me/Library/Containers/some.app/Data/Library/Caches", .appCache),
        ("/Users/me/Library/Application Support/Slack/Cache/Cache_Data", .internalCache),
        ("/Users/me/code/web/dist", .buildOutput),
        ("/Users/me/code/api/bin", .buildOutput),
        ("/Users/me/code/py/venv/lib", .pythonEnvironment),
        ("/Users/me/Downloads/film", .downloads),
    ])
    func doubtfulNeedsReview(path: String, expected: Category) {
        #expect(category(path) == expected)
        #expect(category(path).risk == .review)
    }

    @Test(arguments: [
        "/", "/System", "/Library/Caches", "/private/var", "/Applications/Some.app",
        "/Users", "/Users/me", "/Users/me/Documents/taxes", "/Users/me/Library",
        "/Users/me/Library/Application Support/Arc", "/Users/me/Library/Mail/Cache", "/Users/me/.ssh",
        "/Users/me/code/web", "/Users/me/code/web/.git/objects", "/Users/me/something-new",
        // Similar names and other people's folders must not match the rules.
        "/Users/me/.npm-backup", "/Users/me/Library/Caches2", "/Users/me/code/.npm", "/Users/other/.npm",
    ])
    func everythingElseIsRed(path: String) {
        #expect(category(path).risk == .keep)
    }

    /// There may be databases inside, so no nested rules apply.
    @Test(arguments: ["", "/Data/vms/0", "/Data/Library/Caches", "/Data/Cache"])
    func dockerIsAlwaysRed(suffix: String) {
        #expect(category("/Users/me/Library/Containers/com.docker.docker" + suffix) == .docker)
    }

    @Test(arguments: ["bin", "build", "dist", "obj", "node_modules", "venv"])
    func buildNamesWithoutProjectAreUnknown(name: String) {
        #expect(category("/Users/me/code/scripts/" + name) == .unknown)
    }

    /// Here node_modules is part of an installed program; deleting it would break everything.
    @Test(arguments: [
        "/Users/me/.vscode/extensions/ext/node_modules",
        "/Users/me/.nvm/versions/node/v22/lib/node_modules",
        "/Users/me/.config/tool/node_modules",
        "/Users/me/Library/Application Support/App/node_modules",
        "/Users/me/tools/Some.app/Contents/node_modules",
        "/Applications/Some.app/Contents/node_modules",
        "/Users/other/web/node_modules",
    ])
    func nodeModulesOutsideProjectsAreNotSafe(path: String) {
        #expect(category(path).risk != .safe)
    }

    @Test func fileNamedLikeFolderIsNotMatched() {
        let project = classifier.location(ofFolder: "/Users/me/code/web")
        #expect(classifier.enter(project, "node_modules", isFolder: false).category == .unknown)
    }

    @Test func dataVolumePrefixDoesNotMatter() {
        #expect(category("/System/Volumes/Data/Users/me/.npm") == .packageCache)
        #expect(category("/System/Volumes/Data") == .system)
    }
}

struct CategoryReportTests {
    private let classifier = Classifier(home: "/Users/me", listNames: {
        $0 == "/Users/me/code/web" ? ["package.json"] : []
    })

    private let root = folder("/Users/me", id: 1, [
        folder(".npm", id: 2, [file("cache", 100, id: 3)]),
        folder("Library", id: 4, [
            folder("Logs", id: 18, [folder("Empty", id: 19)]),
            folder("Caches", id: 5, small: 7, [
                folder("Arc", id: 6, [file("a", 300, id: 7)]),
                folder("Yarn", id: 8, [file("b", 200, id: 9)]),
            ]),
            folder("Containers", id: 10, [
                folder("com.docker.docker", id: 11, [file("Docker.raw", 900, id: 12)]),
            ]),
        ]),
        folder("code", id: 13, [
            folder("web", id: 14, [folder("node_modules", id: 15, [file("c", 50, id: 16)])]),
        ]),
        file("unknown.bin", 5000, id: 17),
    ])

    @Test func groupsAreOrderedByRiskAndDoNotOverlap() {
        let groups = classifier.report(for: root)
        #expect(groups.map(\.category) == [.packageCache, .nodeModules, .appCache, .docker])
        #expect(groups.map(\.totalSize) == [300, 50, 300, 900])
        #expect(groups[0].items.map(\.node.name) == ["Yarn", ".npm"])
        #expect(groups[1].items[0].folders.map(\.name) == ["code", "web"])
    }

    @Test func scanningInsideCategoryFindsRoot() {
        let groups = classifier.report(for: folder("/Users/me/.npm", id: 1, [file("x", 10, id: 2)]))
        #expect(groups.map(\.category) == [.packageCache])
        #expect(groups[0].items.map(\.node.name) == ["/Users/me/.npm"])
    }

    @MainActor
    @Test func browserOpensFoundItem() {
        let groups = classifier.report(for: root)
        let browser = FolderBrowser(
            result: ScanResult(root: root, deniedCount: 0, failedCount: 0, duration: .zero),
            rootTitle: "Test", classifier: classifier, categoryGroups: groups)
        browser.showFromRoot(groups[1].items[0])
        #expect(browser.folders.map(\.name) == ["/Users/me", "code", "web"])
        #expect(browser.selectedNode?.name == "node_modules")
        #expect(browser.selectedNode.map { browser.category(of: $0) } == .nodeModules)
    }

    @MainActor
    @Test func removedItemDisappearsEverywhere() async {
        let browser = FolderBrowser(
            result: ScanResult(root: root, deniedCount: 0, failedCount: 0, duration: .zero),
            rootTitle: "Test", classifier: classifier, categoryGroups: classifier.report(for: root))
        browser.showFromRoot(browser.categoryGroups[1].items[0])
        #expect(browser.pathFromRoot(browser.categoryGroups[1].items[0]) == "/Users/me/code/web/node_modules")
        // Delete the web folder, which we are currently inside.
        await browser.remove([FileID(device: 1, inode: 14)])
        #expect(browser.folders.map(\.name) == ["/Users/me", "code"])
        #expect(browser.result.root.allocatedSize == root.allocatedSize - 50)
        #expect(!browser.categoryGroups.contains { $0.category == .nodeModules })
    }
}
