import Foundation
import Observation

/// Compares the current result with one of the earlier ones.
@MainActor
@Observable
final class HistoryModel {
    enum State {
        /// There is nothing to compare with.
        case noEarlier
        case loading
        case ready(old: Snapshot, changes: [SizeChange])
        case failed(String)
    }

    let current: Snapshot
    /// Earlier snapshots, newest first.
    let earlier: [SavedSnapshot]
    /// Why the current snapshot was not saved, if that happened.
    let saveError: String?
    private(set) var state = State.noEarlier
    private(set) var selected: SavedSnapshot?

    private let store: SnapshotStore
    private let classifier: Classifier

    init(current: Snapshot, earlier: [SavedSnapshot], saveError: String?, store: SnapshotStore, classifier: Classifier) {
        self.current = current
        self.earlier = earlier
        self.saveError = saveError
        self.store = store
        self.classifier = classifier
    }

    func compare(with saved: SavedSnapshot) async {
        selected = saved
        state = .loading
        let (store, current, classifier) = (store, current, classifier)
        let result: State
        do {
            let (old, changes) = try await Task.detached {
                let old = try store.load(saved)
                return (old, current.changes(since: old, classifier: classifier))
            }.value
            result = .ready(old: old, changes: changes)
        } catch {
            result = .failed(tr(
                "Could not read the earlier snapshot: \(error.readableMessage)",
                "Не удалось прочитать прошлый снимок: \(error.readableMessage)"))
        }
        // Another snapshot may have been chosen while this one was being compared.
        if selected == saved { state = result }
    }
}
