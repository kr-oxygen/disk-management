import Observation

/// State of the Docker cleanup window.
@MainActor
@Observable
final class DockerModel {
    enum State {
        case loading
        case ready(DockerReport)
        case failed(String)
    }

    private(set) var state = State.loading
    private(set) var isCleaning = false
    private(set) var lastResult: DockerCleaner.Result?
    /// Size of the Docker file on disk before the last cleanup and now.
    private(set) var sizeBefore: Int64?
    private(set) var sizeNow: Int64?
    /// Nothing is selected automatically.
    var selectedImages: Set<DockerImage.ID> = []

    private let cleaner: DockerCleaner

    init(cleaner: DockerCleaner = DockerCleaner()) {
        self.cleaner = cleaner
    }

    func load() async {
        state = .loading
        selectedImages = []
        let cleaner = cleaner
        do {
            state = .ready(try await Task.detached { try cleaner.report() }.value)
        } catch {
            state = .failed((error as? DockerError)?.message ?? error.readableMessage)
        }
        sizeNow = DockerCleaner.diskImageSize()
    }

    func perform(_ action: DockerCleaner.Action) async {
        guard !isCleaning else { return }
        isCleaning = true
        sizeBefore = DockerCleaner.diskImageSize()
        let cleaner = cleaner
        lastResult = await Task.detached { cleaner.perform(action) }.value
        isCleaning = false
        await load()
    }
}
