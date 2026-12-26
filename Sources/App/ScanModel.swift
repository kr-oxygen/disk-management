import Foundation
import Observation

/// Everything that belongs to one scan result.
@MainActor
struct ScanSession {
    let browser: FolderBrowser
    let cleaning: CleaningModel
    let history: HistoryModel
}

/// Scan screen state, like a store in React.
@MainActor
@Observable
final class ScanModel {
    enum State {
        case idle
        case scanning(ScanProgress)
        case finished(ScanSession)
        case failed(String)
    }

    private(set) var state = State.idle
    var target = ScanTarget.home

    private var task: Task<ScanOutput, Error>?
    private let store: SnapshotStore

    init(store: SnapshotStore = SnapshotStore()) {
        self.store = store
    }

    var isScanning: Bool {
        if case .scanning = state { return true }
        return false
    }

    func scan() async {
        guard !isScanning else { return }
        state = .scanning(ScanProgress())
        let folder = target.url
        let target = target
        let isWholeDisk = target == .wholeDisk
        let classifier = Classifier()
        let store = store

        // Task.detached moves work off the main thread, like Task.Run in C#.
        let task = Task.detached(priority: .userInitiated) {
            var result = try FolderScanner.scan(folder) { progress in
                Task { @MainActor in self.update(progress) }
            }
            if isWholeDisk, let used = VolumeSpace.used(at: folder) {
                result.unaccountedSize = max(0, used - result.root.allocatedSize)
            }
            let snapshot = Snapshot(
                root: result.root, date: .now, hasFullAccess: FullDiskAccess.check() == .allowed)
            let earlier = store.list(rootPath: snapshot.rootPath)
            var saveError: String?
            do { try store.save(snapshot) } catch { saveError = error.readableMessage }
            return ScanOutput(
                result: result, groups: classifier.report(for: result.root),
                snapshot: snapshot, earlier: earlier, saveError: saveError)
        }
        self.task = task

        do {
            let output = try await task.value
            let browser = FolderBrowser(
                result: output.result, rootTitle: target.title, classifier: classifier, categoryGroups: output.groups)
            let history = HistoryModel(
                current: output.snapshot, earlier: output.earlier, saveError: output.saveError,
                store: store, classifier: classifier)
            if let last = output.earlier.first { await history.compare(with: last) }
            state = .finished(ScanSession(browser: browser, cleaning: CleaningModel(), history: history))
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.readableMessage)
        }
        self.task = nil
    }

    func cancel() {
        task?.cancel()
    }

    private func update(_ progress: ScanProgress) {
        // The last message may arrive after the scan has finished.
        if isScanning { state = .scanning(progress) }
    }
}

/// What the background task hands over to the main thread.
private struct ScanOutput: Sendable {
    let result: ScanResult
    let groups: [CategoryGroup]
    let snapshot: Snapshot
    let earlier: [SavedSnapshot]
    let saveError: String?
}
