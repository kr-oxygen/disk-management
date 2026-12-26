import Foundation

/// One log record. Each deletion has two: before it starts and with the outcome.
struct JournalEntry: Codable, Identifiable, Equatable, Sendable {
    enum Event: String, Codable, Sendable {
        case started
        case trashed
        /// Permanently deleted by a Docker command.
        case erased
        case failed
    }

    var id = UUID()
    let date: Date
    let event: Event
    /// The path or, for Docker, the command that was run.
    let path: String
    let size: Int64
    let category: String
    /// Where the item is in the Trash.
    var trashPath: String?
    var error: String?
}

/// Deletion log: a text file with one JSON record per line. Only ever appended to.
struct Journal: Sendable {
    static let defaultURL = URL.applicationSupportDirectory
        .appending(path: "Disk Management/journal.jsonl")

    let url: URL

    init(url: URL = Journal.defaultURL) {
        self.url = url
    }

    func append(_ entry: JournalEntry) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let line = try encoder.encode(entry) + Data("\n".utf8)

        // 0o600: only the owner can see the paths.
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try file.write(contentsOf: line)
        // Wait until it is on disk: the log must survive a crash.
        try file.synchronize()
    }

    /// Newest first. Broken lines are skipped, so that one does not cost us the rest.
    func entries() -> [JournalEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return data.split(separator: UInt8(ascii: "\n"))
            .compactMap { try? decoder.decode(JournalEntry.self, from: $0) }
            .reversed()
    }
}
