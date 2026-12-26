import Foundation

/// Walks a folder on several threads and counts the space used. Only reads names and sizes, changes nothing.
///
/// Uses system calls (`openat`, `readdir`, `fstatat`) instead of `FileManager`:
/// with millions of files, creating a `URL` for each is too expensive.
///
/// How it works: one folder is one job in a shared queue. A thread reads a folder and queues its subfolders;
/// once all of them are done, the folder becomes a `ScanNode` and is added to its parent.
enum FolderScanner {
    typealias ProgressHandler = (ScanProgress) -> Void

    /// Anything smaller goes into the folder's summary.
    static let defaultSmallLimit: Int64 = 1_000_000
    static let defaultThreadCount = min(8, max(2, ProcessInfo.processInfo.activeProcessorCount))

    /// Synchronous and slow, so call it from a background task (`Task.detached`, similar to `Task.Run`).
    /// Throws `CancellationError` when the task is cancelled.
    static func scan(
        _ folder: URL,
        smallLimit: Int64 = defaultSmallLimit,
        threadCount: Int = defaultThreadCount,
        onProgress: ProgressHandler = { _ in }
    ) throws -> ScanResult {
        let start = ContinuousClock.now
        raiseOpenFilesLimit()
        var info = stat()
        guard stat(folder.path, &info) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let root = FolderWork(name: folder.path, info: info, parent: nil)
        let state = ScanState(root: root, smallLimit: smallLimit)

        onProgress(ScanProgress())
        for _ in 0..<threadCount {
            let thread = Thread { state.work() }
            thread.qualityOfService = .userInitiated
            thread.start()
        }
        // This task does not scan: it watches for cancellation and reports progress every 0.1 s.
        while !state.waitUntilFinished(seconds: 0.1) {
            if Task.isCancelled { state.stop() }
            onProgress(state.progress())
        }
        try Task.checkCancellation()

        let rootNode = HardLinkResolver.resolve(root, smallLimit: smallLimit)
        onProgress(ScanProgress(
            itemCount: rootNode.itemCount, allocatedSize: rootNode.allocatedSize, currentPath: folder.path))
        let counts = state.problemCounts()
        return ScanResult(
            root: rootNode, deniedCount: counts.denied, failedCount: counts.failed,
            duration: ContinuousClock.now - start)
    }

    /// A folder stays open until all its subfolders are opened, and windowed apps are limited to 256 open files.
    private static func raiseOpenFilesLimit() {
        var limit = rlimit()
        let wanted = rlim_t(OPEN_MAX)
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0, limit.rlim_cur < wanted else { return }
        limit.rlim_cur = min(wanted, limit.rlim_max)
        setrlimit(RLIMIT_NOFILE, &limit)
    }
}

/// A file with several names on disk. They share the same space, so it is counted once.
private struct LinkedFile {
    let name: String
    let id: FileID
    let size: Int64
}

/// A folder being processed. It is a class because both the queue and its subfolders refer to it.
///
/// `@unchecked Sendable` means that safety is up to us, not the compiler. The rule is:
/// only one thread touches a folder while reading it; the fields below the mark change under the `ScanState` lock.
private final class FolderWork: @unchecked Sendable {
    let name: String
    let info: stat
    var totals: FolderTotals
    var problem: ScanNode.Problem?
    var linkedFiles: [LinkedFile] = []
    var stream: UnsafeMutablePointer<DIR>?

    // MARK: Under the lock
    var parent: FolderWork?
    /// How many subfolders are not opened yet. They are opened relative to this folder, so it must stay open.
    var unopenedCount = 0
    /// How many subfolders are not counted yet.
    var unfinishedCount = 0
    /// Subfolders containing hard links: their size is known only at the very end.
    var foldersWithLinks: [FolderWork] = []

    init(name: String, info: stat, parent: FolderWork?) {
        self.name = name
        self.info = info
        self.parent = parent
        totals = FolderTotals(info)
    }

    deinit { closeStream() }

    func closeStream() {
        if let stream { closedir(stream) }
        stream = nil
    }

    var hasLinks: Bool { !linkedFiles.isEmpty || !foldersWithLinks.isEmpty }

    func makeNode() -> ScanNode { totals.node(name: name, problem: problem) }
}

/// State shared by the threads: the folder queue and the counters.
private final class ScanState: @unchecked Sendable {
    /// What a thread counted in one folder. Collected locally to take the lock less often.
    private struct Counts {
        var items = 0
        var size: Int64 = 0
        var denied = 0
        var failed = 0
    }

    private let root: FolderWork
    private let smallLimit: Int64

    /// A lock that can also wait for an event, like Monitor.Wait/Pulse in C#.
    private let condition = NSCondition()
    private var queue: [FolderWork]
    private var isFinished = false
    private var isStopped = false
    private var activeThreads = 0
    private var waitingThreads = 0
    private var total = Counts()
    private var lastFolder: FolderWork

    init(root: FolderWork, smallLimit: Int64) {
        self.root = root
        self.smallLimit = smallLimit
        queue = [root]
        lastFolder = root
    }

    // MARK: For the watching task

    /// true when everything is counted or the threads have stopped after cancellation.
    func waitUntilFinished(seconds: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: seconds)
        return condition.withLock {
            // We may be woken early, so wait in a loop. false from wait means the time is up.
            while !isDone, condition.wait(until: deadline) {}
            return isDone
        }
    }

    private var isDone: Bool { (isFinished || isStopped) && activeThreads == 0 }

    func stop() {
        condition.withLock {
            isStopped = true
            queue = []
            condition.broadcast()
        }
    }

    func progress() -> ScanProgress {
        condition.withLock {
            var names: [String] = []
            var folder: FolderWork? = lastFolder
            while let current = folder {
                names.append(current.name)
                folder = current.parent
            }
            return ScanProgress(
                itemCount: total.items, allocatedSize: total.size,
                currentPath: names.reversed().joined(separator: "/"))
        }
    }

    func problemCounts() -> (denied: Int, failed: Int) {
        condition.withLock { (total.denied, total.failed) }
    }

    // MARK: For the worker threads

    func work() {
        // Ask the system not to download iCloud folders if we look into them.
        setiopolicy_np(
            IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        while let folder = takeNext() {
            var counts = Counts()
            let hasOpened = open(folder, &counts)
            let subfolders = hasOpened ? read(folder, &counts) : []
            finishReading(folder, subfolders, counts)
        }
    }

    private func takeNext() -> FolderWork? {
        condition.withLock {
            while queue.isEmpty, !isFinished, !isStopped {
                waitingThreads += 1
                condition.wait()
                waitingThreads -= 1
            }
            guard !isFinished, !isStopped, let folder = queue.popLast() else { return nil }
            // Take from the end: going deep rather than wide keeps the number of open folders and queued jobs low.
            activeThreads += 1
            lastFolder = folder
            return folder
        }
    }

    private func open(_ folder: FolderWork, _ counts: inout Counts) -> Bool {
        let descriptor: Int32
        if let parentStream = folder.parent?.stream {
            descriptor = openat(dirfd(parentStream), folder.name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        } else {
            // The chosen folder may itself be a link, so it is the only one opened without O_NOFOLLOW.
            descriptor = Darwin.open(folder.name, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        }
        let openError = errno
        if let parent = folder.parent {
            condition.withLock {
                parent.unopenedCount -= 1
                if parent.unopenedCount == 0 { parent.closeStream() }
            }
        }
        counts.items += 1
        counts.size += folder.totals.size
        guard descriptor >= 0 else {
            // ENOENT: the folder was deleted while waiting in the queue. That is fine.
            if openError != ENOENT { folder.problem = Self.problem(openError, &counts) }
            return false
        }
        guard let stream = fdopendir(descriptor) else {
            folder.problem = Self.problem(errno, &counts)
            close(descriptor)
            return false
        }
        folder.stream = stream
        return true
    }

    /// Counts the folder's files and returns the subfolders to walk.
    private func read(_ folder: FolderWork, _ counts: inout Counts) -> [FolderWork] {
        guard let stream = folder.stream else { return [] }
        let descriptor = dirfd(stream)
        var subfolders: [FolderWork] = []
        while true {
            // readdir returns nil both at the end and on error; errno tells them apart.
            errno = 0
            guard let entry = readdir(stream) else {
                if errno != 0 { folder.problem = Self.problem(errno, &counts) }
                return subfolders
            }
            let name = Self.namePointer(entry)
            if Self.isDotOrDotDot(name) { continue }

            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                // ENOENT: the file was deleted while we were reading the folder. That is fine.
                if errno != ENOENT { counts.failed += 1 }
                continue
            }
            if info.st_mode & S_IFMT != S_IFDIR {
                addFile(name, info, to: folder, &counts)
            } else if info.st_dev != folder.info.st_dev {
                addSkipped(name, info, .otherVolume, to: folder, &counts)
            } else if info.st_flags & UInt32(SF_DATALESS) != 0 {
                addSkipped(name, info, .notDownloaded, to: folder, &counts)
            } else {
                subfolders.append(FolderWork(name: String(cString: name), info: info, parent: folder))
            }
        }
    }

    private func addFile(_ name: UnsafePointer<CChar>, _ info: stat, to folder: FolderWork, _ counts: inout Counts) {
        counts.items += 1
        let size = info.allocatedSize
        if info.st_nlink > 1 {
            folder.linkedFiles.append(LinkedFile(name: String(cString: name), id: FileID(info), size: size))
            return
        }
        counts.size += size
        if size < smallLimit {
            folder.totals.addSmall(itemCount: 1, size: size)
        } else {
            folder.totals.addFile(String(cString: name), FileID(info), size: size, smallLimit: smallLimit)
        }
    }

    private func addSkipped(
        _ name: UnsafePointer<CChar>, _ info: stat, _ problem: ScanNode.Problem,
        to folder: FolderWork, _ counts: inout Counts
    ) {
        counts.items += 1
        // Space on another volume does not count towards ours.
        folder.totals.addBig(FolderTotals(info, size: 0).node(name: String(cString: name), problem: problem))
    }

    private func finishReading(_ folder: FolderWork, _ subfolders: [FolderWork], _ counts: Counts) {
        let isWaitingForSubfolders = condition.withLock {
            total.items += counts.items
            total.size += counts.size
            total.denied += counts.denied
            total.failed += counts.failed
            guard !subfolders.isEmpty else { return false }
            if !isStopped {
                folder.unopenedCount = subfolders.count
                folder.unfinishedCount = subfolders.count
                queue += subfolders
            }
            finishJob()
            return true
        }
        if isWaitingForSubfolders { return }

        folder.closeStream()
        attachToParent(folder)
        condition.withLock { finishJob() }
    }

    /// Call under the lock. Wakes the others only when there is a reason to: there are millions of folders.
    private func finishJob() {
        activeThreads -= 1
        if isDone || !queue.isEmpty && waitingThreads > 0 { condition.broadcast() }
    }

    /// Adds a finished folder to its parent and, if the parent is now finished too, continues upwards.
    private func attachToParent(_ finished: FolderWork) {
        var folder = finished
        while true {
            // A folder with links is not collapsed yet: its size is still unknown.
            let node = folder.hasLinks ? nil : folder.makeNode()
            let next: FolderWork? = condition.withLock {
                guard let parent = folder.parent else {
                    isFinished = !isStopped
                    return nil
                }
                if let node {
                    parent.totals.add(node, smallLimit: smallLimit)
                } else {
                    parent.foldersWithLinks.append(folder)
                }
                // Otherwise the parent and the folder would keep each other in memory forever.
                if lastFolder === folder { lastFolder = parent }
                folder.parent = nil
                parent.unfinishedCount -= 1
                return parent.unfinishedCount == 0 ? parent : nil
            }
            guard let next else { return }
            folder = next
        }
    }

    private static func problem(_ code: Int32, _ counts: inout Counts) -> ScanNode.Problem {
        if code == EACCES || code == EPERM {
            counts.denied += 1
            return .accessDenied
        }
        counts.failed += 1
        return .failed(code: code)
    }

    /// The name is stored inside the `dirent` record; use a pointer to it to avoid creating a string for every file.
    private static let nameOffset = MemoryLayout<dirent>.offset(of: \.d_name)!

    private static func namePointer(_ entry: UnsafeMutablePointer<dirent>) -> UnsafePointer<CChar> {
        UnsafeRawPointer(entry).advanced(by: nameOffset).assumingMemoryBound(to: CChar.self)
    }

    private static func isDotOrDotDot(_ name: UnsafePointer<CChar>) -> Bool {
        let dot = CChar(UInt8(ascii: "."))
        return name[0] == dot && (name[1] == 0 || (name[1] == dot && name[2] == 0))
    }
}

/// Decides which folder gets the space of a file with several names: the first one alphabetically.
/// Threads run in random order, but the result must be the same from one run to the next.
private enum HardLinkResolver {
    static func resolve(_ root: FolderWork, smallLimit: Int64) -> ScanNode {
        // The folder first, then its contents. No recursion: deep folders would overflow the stack.
        var ordered: [(folder: FolderWork, parent: FolderWork?)] = []
        var stack: [(folder: FolderWork, parent: FolderWork?)] = [(root, nil)]
        while let item = stack.popLast() {
            ordered.append(item)
            let folder = item.folder
            stack += folder.foldersWithLinks.sorted { $0.name > $1.name }.map { ($0, folder) }
        }

        var counted: Set<FileID> = []
        for (folder, _) in ordered {
            for file in folder.linkedFiles.sorted(by: { $0.name < $1.name }) {
                let size = counted.insert(file.id).inserted ? file.size : 0
                folder.totals.addFile(file.name, file.id, size: size, smallLimit: smallLimit)
            }
        }
        // In reverse order: by the time we reach a folder, everything inside it has been added.
        for (folder, parent) in ordered.reversed() {
            parent?.totals.add(folder.makeNode(), smallLimit: smallLimit)
        }
        return root.makeNode()
    }
}

/// Accumulates the contents of one folder as we go through it.
private struct FolderTotals {
    let id: FileID
    var size: Int64
    var itemCount = 1
    var children: [ScanNode] = []
    var small = ScanNode.Small()

    init(_ info: stat, size: Int64? = nil) {
        id = FileID(info)
        self.size = size ?? info.allocatedSize
    }

    mutating func add(_ child: ScanNode, smallLimit: Int64) {
        // A folder with a problem is never hidden, even a small one: the user should know about it.
        // If the problem is deeper, the folder still has child nodes.
        let canCollapse = child.allocatedSize < smallLimit && child.problem == nil && child.children.isEmpty
        if canCollapse {
            addSmall(itemCount: child.itemCount, size: child.allocatedSize)
        } else {
            addBig(child)
        }
    }

    mutating func addFile(_ name: String, _ id: FileID, size: Int64, smallLimit: Int64) {
        if size < smallLimit {
            addSmall(itemCount: 1, size: size)
        } else {
            addBig(ScanNode(
                name: name, id: id, kind: .file, allocatedSize: size,
                itemCount: 1, children: [], small: .init(), problem: nil))
        }
    }

    mutating func addSmall(itemCount count: Int, size added: Int64) {
        small.itemCount += count
        small.allocatedSize += added
        itemCount += count
        size += added
    }

    mutating func addBig(_ node: ScanNode) {
        children.append(node)
        itemCount += node.itemCount
        size += node.allocatedSize
    }

    func node(name: String, problem: ScanNode.Problem?) -> ScanNode {
        ScanNode(
            name: name, id: id, kind: .folder, allocatedSize: size, itemCount: itemCount,
            // Equal sizes are ordered by name: the order must not depend on which thread was faster.
            children: children.sorted { ($1.allocatedSize, $0.name) < ($0.allocatedSize, $1.name) },
            small: small, problem: problem
        )
    }
}

private extension FileID {
    init(_ info: stat) {
        self.init(device: info.st_dev, inode: info.st_ino)
    }
}

private extension stat {
    /// st_blocks is always in units of 512 bytes, whatever the disk's block size.
    var allocatedSize: Int64 { Int64(st_blocks) * 512 }
}
