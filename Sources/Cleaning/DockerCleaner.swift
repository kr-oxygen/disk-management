import Foundation

/// Cleans Docker with its own commands. Nothing can be restored: there is no Trash here.
struct DockerCleaner: Sendable {
    /// A single user action.
    enum Action: Equatable, Sendable {
        case pruneBuildCache(size: Int64)
        case removeImages([DockerImage])

        /// What exactly will be run.
        var commands: [DockerCommand] {
            switch self {
            case .pruneBuildCache: [.pruneBuildCache]
            // By name: an image can have several, and only the selected one must be removed.
            case .removeImages(let images): images.map { .removeImage(reference: $0.name ?? $0.imageID) }
            }
        }

        var size: Int64 {
            switch self {
            case .pruneBuildCache(let size): size
            case .removeImages(let images): images.reduce(0) { $0 + $1.uniqueSize }
            }
        }
    }

    struct Result: Equatable, Sendable {
        var completed = 0
        var errors: [String] = []
    }

    let journal: Journal
    private let run: DockerRunner

    init(journal: Journal = Journal(), run: @escaping DockerRunner = DockerProcess.run) {
        self.journal = journal
        self.run = run
    }

    func report() throws -> DockerReport {
        try DockerReport(json: run(.usage))
    }

    /// Call off the main thread: cleaning the cache can take minutes.
    func perform(_ action: Action) -> Result {
        var result = Result()
        switch action {
        case .pruneBuildCache(let size):
            execute(.pruneBuildCache, size: size, into: &result) {}
        case .removeImages(let images):
            for (image, command) in zip(images, action.commands) {
                execute(command, size: image.uniqueSize, into: &result) { try verify(image) }
            }
        }
        return result
    }

    /// The same order as for files: log, check, act, log.
    private func execute(
        _ command: DockerCommand, size: Int64, into result: inout Result, check: () throws -> Void
    ) {
        func entry(_ event: JournalEntry.Event, error: String? = nil) -> JournalEntry {
            JournalEntry(date: .now, event: event, path: command.text, size: size,
                         category: Category.docker.id, error: error)
        }
        do {
            try journal.append(entry(.started))
        } catch {
            result.errors.append(tr(
                "Could not write to the log: \(error.readableMessage)",
                "Не удалось записать в журнал: \(error.readableMessage)"))
            return
        }
        do {
            try check()
            _ = try run(command)
            result.completed += 1
            try? journal.append(entry(.erased))
        } catch {
            let message = (error as? DockerError)?.message ?? error.readableMessage
            result.errors.append("\(command.text): \(message)")
            try? journal.append(entry(.failed, error: message))
        }
    }

    /// The name may have moved to another image, for example after a new build.
    private func verify(_ image: DockerImage) throws {
        if let protection = image.protection { throw DockerError.failed(protection) }
        guard let name = image.name else { return }
        let currentID = String(decoding: try run(.imageID(name: name)), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard currentID == image.imageID else {
            throw DockerError.failed(tr(
                "This name now belongs to a different image. Refresh the list.",
                "Под этим именем теперь другой образ. Обновите список."))
        }
    }

    /// How much space the file in which Docker keeps everything takes up.
    static func diskImageSize(
        home: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> Int64? {
        var info = stat()
        let path = home + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        return lstat(path, &info) == 0 ? Int64(info.st_blocks) * 512 : nil
    }
}
