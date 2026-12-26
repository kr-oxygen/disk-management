import Foundation
import Testing

private let usageJSON = Data("""
{"Images":[
 {"ID":"sha256:aaa","Repository":"my-app","Tag":"latest","UniqueSize":"589.9MB","Containers":"0","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"867MB"},
 {"ID":"sha256:bbb","Repository":"postgres","Tag":"16","UniqueSize":"1.27GB","Containers":"1","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"1.3GB"},
 {"ID":"sha256:ccc","Repository":"<none>","Tag":"<none>","UniqueSize":"36.9kB","Containers":"0","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"1MB"},
 {"ID":"sha256:ddd","Repository":"registry.k8s.io/etcd","Tag":"3.5","UniqueSize":"213MB","Containers":"0","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"213MB"},
 {"ID":"sha256:eee","Repository":"odd","Tag":"1","UniqueSize":"1MB","Containers":"N/A","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"1MB"},
 {"ID":"sha256:aaa","Repository":"my-app","Tag":"v1","UniqueSize":"0B","Containers":"0","CreatedAt":"2026-11-13 17:55:16 +0200 EET","Size":"867MB"}],
 "Containers":[],
 "Volumes":[{"Name":"db","Size":"851MB","Links":"1"},{"Name":"old","Size":"0B","Links":"0"}],
 "BuildCache":[{"Size":"20GB","Shared":"false","InUse":"false"},{"Size":"5GB","Shared":"true","InUse":"false"},{"Size":"1GB","Shared":"false","InUse":"true"}]}
""".utf8)

/// A fake Docker: remembers commands and runs nothing.
private final class FakeDocker: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [DockerCommand] = []
    private let answer: @Sendable (DockerCommand) throws -> Data

    init(answer: @escaping @Sendable (DockerCommand) throws -> Data) { self.answer = answer }

    var commands: [DockerCommand] { lock.withLock { log } }

    func run(_ command: DockerCommand) throws -> Data {
        lock.withLock { log.append(command) }
        return try answer(command)
    }
}

struct DockerTests {
    private func journal() throws -> Journal {
        Journal(url: try TemporaryFolder().url.appending(path: "journal.jsonl"))
    }

    private func image(_ name: String) throws -> DockerImage {
        try #require(DockerReport(json: usageJSON).images.first { $0.name == name })
    }

    @Test func reportIsParsed() throws {
        let report = try DockerReport(json: usageJSON)
        #expect(report.images.map(\.name) == ["postgres:16", "my-app:latest", "registry.k8s.io/etcd:3.5", "odd:1", nil, "my-app:v1"])
        #expect(report.images.map(\.risk) == [.keep, .review, .keep, .keep, .safe, .review])
        #expect(report.buildCacheSize == 20_000_000_000)
        #expect(report.volumesSize == 851_000_000)
        #expect(report.images.first?.created == "13/11/2026")
        // Two names of one image are selected independently.
        #expect(Set(report.images.map(\.id)).count == report.images.count)
    }

    @Test(arguments: [("20.75GB", 20_750_000_000), ("36.9kB", 36_900), ("0B", 0), ("N/A", 0), ("", 0)] as [(String, Int64)])
    func sizeIsParsed(text: String, expected: Int64) {
        #expect(DockerReport.bytes(text) == expected)
    }

    /// Commands for volumes and forced image removal must never appear.
    @Test func commandsAreExact() {
        #expect(DockerCommand.pruneBuildCache.text == "docker builder prune --builder default --all --force")
        #expect(DockerCommand.removeImage(reference: "a:1").arguments == ["image", "rm", "a:1"])
        let all: [DockerCommand] = [.usage, .imageID(name: "a"), .pruneBuildCache, .removeImage(reference: "a")]
        #expect(!all.contains { $0.text.contains("volume") })
    }

    @Test func imageIsRemovedAndLogged() throws {
        let docker = FakeDocker { $0 == .imageID(name: "my-app:latest") ? Data("sha256:aaa\n".utf8) : Data() }
        let journal = try journal()
        let result = DockerCleaner(journal: journal, run: docker.run).perform(.removeImages([try image("my-app:latest")]))
        #expect(result == .init(completed: 1, errors: []))
        #expect(docker.commands == [.imageID(name: "my-app:latest"), .removeImage(reference: "my-app:latest")])
        #expect(journal.entries().map(\.event) == [.erased, .started])
        #expect(journal.entries().first?.path == "docker image rm my-app:latest")
    }

    @Test func rebuiltImageIsNotRemoved() throws {
        let docker = FakeDocker { _ in Data("sha256:new".utf8) }
        let result = DockerCleaner(journal: try journal(), run: docker.run)
            .perform(.removeImages([try image("my-app:latest")]))
        #expect(result.completed == 0)
        #expect(docker.commands == [.imageID(name: "my-app:latest")])
    }

    @Test(arguments: ["postgres:16", "registry.k8s.io/etcd:3.5", "odd:1"])
    func protectedImageIsNotRemoved(name: String) throws {
        let docker = FakeDocker { _ in Data() }
        let result = DockerCleaner(journal: try journal(), run: docker.run).perform(.removeImages([try image(name)]))
        #expect(result.completed == 0)
        #expect(docker.commands.isEmpty)
    }

    @Test func nothingRunsWithoutJournal() {
        let docker = FakeDocker { _ in Data() }
        let cleaner = DockerCleaner(journal: Journal(url: URL(filePath: "/nonexistent/journal")), run: docker.run)
        #expect(cleaner.perform(.pruneBuildCache(size: 1)).completed == 0)
        #expect(docker.commands.isEmpty)
    }

    @Test func failureIsReportedAndLogged() throws {
        let journal = try journal()
        let docker = FakeDocker { _ in throw DockerError.failed("busy") }
        let result = DockerCleaner(journal: journal, run: docker.run).perform(.pruneBuildCache(size: 1))
        #expect(result.errors.count == 1)
        #expect(journal.entries().first?.event == .failed)
        #expect(DockerProcess.error(from: Data("Cannot connect to the Docker daemon at x".utf8)) == .notRunning)
    }
}
