import Foundation

/// Every command the app can send to Docker. There are no others, and none for volumes on purpose:
/// volumes may contain databases.
enum DockerCommand: Equatable, Sendable {
    case usage
    case imageID(name: String)
    case pruneBuildCache
    case removeImage(reference: String)

    var arguments: [String] {
        switch self {
        case .usage: ["system", "df", "-v", "--format", "{{json .}}"]
        case .imageID(let name): ["image", "inspect", "--format", "{{.Id}}", name]
        case .pruneBuildCache: ["builder", "prune", "--builder", "default", "--all", "--force"]
        // Without --force: Docker itself refuses if a container uses the image.
        case .removeImage(let reference): ["image", "rm", reference]
        }
    }

    /// Shown to the user and written to the log.
    var text: String { (["docker"] + arguments).joined(separator: " ") }
}

enum DockerError: Error, Equatable {
    case notInstalled
    case notRunning
    case failed(String)

    var message: String {
        switch self {
        case .notInstalled: tr("Docker is not installed.", "Docker не установлен.")
        case .notRunning: tr(
            "Docker is not running. Open Docker Desktop, wait until it starts and press Refresh.",
            "Docker не запущен. Откройте Docker Desktop, дождитесь запуска и нажмите «Обновить».")
        case .failed(let text): text
        }
    }
}

/// Runs commands and returns their output. Replaced in tests.
typealias DockerRunner = @Sendable (DockerCommand) throws -> Data

enum DockerProcess {
    /// Apps launched from Finder do not see the terminal's PATH, so we look for the program ourselves.
    private static let programs = [
        "/usr/local/bin/docker", "/opt/homebrew/bin/docker",
        "/Applications/Docker.app/Contents/Resources/bin/docker",
    ]

    static let run: DockerRunner = { command in
        guard let program = programs.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw DockerError.notInstalled
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let socket = [home + "/.docker/run/docker.sock", "/var/run/docker.sock"]
            .first { FileManager.default.fileExists(atPath: $0) }
        guard let socket else { throw DockerError.notRunning }

        let process = Process()
        process.executableURL = URL(filePath: program)
        // The address is explicit: Docker may be set up to use a remote server, but only this computer is cleaned.
        process.arguments = ["--host", "unix://" + socket] + command.arguments
        process.standardInput = FileHandle.nullDevice
        // Both streams go to temporary files rather than a Pipe: a pipe fills up and Docker hangs waiting.
        let output = try TemporaryOutput()
        let errors = try TemporaryOutput()
        process.standardOutput = output.handle
        process.standardError = errors.handle
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw error(from: try errors.read()) }
        return try output.read()
    }

    /// Nameless temporary file: `tmpfile` creates it already unlinked, and it disappears once closed.
    private final class TemporaryOutput {
        private let file: UnsafeMutablePointer<FILE>
        let handle: FileHandle

        init() throws {
            guard let file = tmpfile() else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            self.file = file
            handle = FileHandle(fileDescriptor: fileno(file), closeOnDealloc: false)
        }

        deinit { fclose(file) }

        func read() throws -> Data {
            try handle.seek(toOffset: 0)
            return try handle.readToEnd() ?? Data()
        }
    }

    static func error(from output: Data) -> DockerError {
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.contains("Cannot connect to the Docker daemon") ? .notRunning : .failed(text)
    }
}
