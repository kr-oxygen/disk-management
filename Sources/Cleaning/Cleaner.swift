import Foundation

/// The only place in the app that removes the user's files, and only to the Trash.
struct Cleaner: Sendable {
    /// Moves an item to the Trash and returns its new location. Replaced in tests.
    typealias MoveToTrash = @Sendable (URL) throws -> URL

    let policy: CleaningPolicy
    let classifier: Classifier
    let journal: Journal
    private let moveToTrash: MoveToTrash

    init(
        policy: CleaningPolicy = CleaningPolicy(),
        classifier: Classifier = Classifier(),
        journal: Journal = Journal(),
        moveToTrash: @escaping MoveToTrash = Cleaner.systemTrash
    ) {
        self.policy = policy
        self.classifier = classifier
        self.journal = journal
        self.moveToTrash = moveToTrash
    }

    static let systemTrash: MoveToTrash = { url in
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return (result as URL?) ?? url
    }

    /// A failure with one item does not affect the others. Call off the main thread.
    func clean(_ items: [CleaningItem]) -> [CleaningResult] {
        items.map { CleaningResult(item: $0, outcome: clean($0)) }
    }

    private func clean(_ item: CleaningItem) -> CleaningResult.Outcome {
        do {
            try journal.append(entry(item, .started))
        } catch {
            // If it cannot be logged, it is not deleted.
            return .failed(tr(
                "Could not write to the log: \(error.readableMessage)",
                "Не удалось записать в журнал: \(error.readableMessage)"))
        }

        let outcome = verifyAndTrash(item)
        // If the outcome cannot be written, the log still has the “started” record.
        try? journal.append(entry(item, outcome))
        return outcome
    }

    private func verifyAndTrash(_ item: CleaningItem) -> CleaningResult.Outcome {
        // Nothing extra may happen between the check and the move: the less time passes,
        // the smaller the chance that the item gets swapped.
        if let rejection = verify(item) { return .rejected(rejection) }
        do {
            let trashed = try moveToTrash(URL(filePath: item.path, directoryHint: item.isFolder ? .isDirectory : .notDirectory))
            guard Self.info(trashed.path).map({ FileID(device: $0.st_dev, inode: $0.st_ino) }) == item.id else {
                return .failed(tr(
                    "The wrong item ended up in the Trash, please check it: \(trashed.path)",
                    "В Корзину попал не тот объект, проверьте её: \(trashed.path)"))
            }
            return .trashed(to: trashed.path)
        } catch {
            return .failed(error.readableMessage)
        }
    }

    /// Whether everything is still as it was when selected. nil means it can be deleted.
    func verify(_ item: CleaningItem) -> Rejection? {
        guard let info = Self.info(item.path) else { return .missing }
        let expectedType = item.isFolder ? S_IFDIR : S_IFREG
        guard FileID(device: info.st_dev, inode: info.st_ino) == item.id, info.st_mode & S_IFMT == expectedType else {
            return .changed
        }
        // If one of the parent folders has become a link, the real path will be different.
        let parent = URL(filePath: item.path).deletingLastPathComponent().path
        guard let realParent = Self.realPath(parent), realParent == parent else { return .pathHasLink }

        let category = classifier.category(of: item.path, isFolder: item.isFolder)
        if let rejection = policy.rejection(path: item.path, category: category) { return rejection }
        if category.risk > item.category.risk { return .riskIncreased(category) }
        return nil
    }

    private static func info(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private func entry(_ item: CleaningItem, _ event: JournalEntry.Event) -> JournalEntry {
        JournalEntry(date: .now, event: event, path: item.path, size: item.size, category: item.category.id)
    }

    private func entry(_ item: CleaningItem, _ outcome: CleaningResult.Outcome) -> JournalEntry {
        var result: JournalEntry
        switch outcome {
        case .trashed(let path):
            result = entry(item, .trashed)
            result.trashPath = path
        case .rejected(let rejection):
            result = entry(item, .failed)
            result.error = rejection.message
        case .failed(let message):
            result = entry(item, .failed)
            result.error = message
        }
        return result
    }
}
