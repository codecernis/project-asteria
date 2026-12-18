import Foundation
import Observation

/// Runs the bundled compiler on one EPUB at a time and keeps a row for each.
/// It speaks the compiler's `--porcelain` lines; it never touches a pack itself.
@Observable
final class Importer {
    enum State: Equatable { case waiting, working(Double), asking, done, failed(String) }

    struct Job: Identifiable {
        let id: UUID
        let file: URL
        var title: String?
        var bookID: String?
        var state: State
        /// Came from the watched folder, so it comes back at the next launch if quit first.
        var watched = false
        var needsYou: Bool {
            switch state {
            case .asking, .failed: true
            default: false
            }
        }
        /// Not added, failed or turned down yet.
        var unfinished: Bool {
            switch state {
            case .waiting, .working, .asking: true
            case .done, .failed: false
            }
        }
    }

    private(set) var jobs: [Job] = [] { didSet { onJobs?() } }
    /// Called whenever a row changes.
    @ObservationIgnored var onJobs: (() -> Void)?
    /// Called with a book's id once its pack is whole on disk.
    @ObservationIgnored var onDone: ((String) -> Void)?
    /// How long "Added" stays on screen.
    @ObservationIgnored var doneSeconds = 4.0
    @ObservationIgnored private var replacing: Set<UUID> = []
    @ObservationIgnored private var running: (id: UUID, process: Process, replace: Bool)?
    /// The library folder is changing.
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var exitWaiters: [CheckedContinuation<Void, Never>] = []

    /// The home the app opened, which the compiler must use too: it works out its own otherwise, and a session on the
    /// old home would import into the new one.
    @ObservationIgnored var home: URL?

    /// The compiler sits beside the app's own executable.
    static let tool = Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "asteria-book")

    /// Books added by hand that quitting now would lose.
    var unfinishedByHand: Int { jobs.filter { $0.unfinished && !$0.watched }.count }

    var runningProcessID: Int32? { running?.process.processIdentifier }

    /// A file that can't be an EPUB still gets a row saying so.
    func add(_ files: [URL], replacing replace: Bool = false, watched: Bool = false) {
        for file in files {
            var job = Job(id: UUID(), file: file, title: nil, bookID: nil, state: .waiting, watched: watched)
            let folder = (try? file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if folder || file.pathExtension.lowercased() != "epub" {
                job.state = .failed("This isn't an EPUB.")
            } else if replace {
                replacing.insert(job.id)
            }
            jobs.append(job)
        }
        pump()
    }

    func replace(_ id: UUID) {
        guard let i = index(id), jobs[i].state == .asking else { return }
        replacing.insert(id)
        jobs[i].state = .waiting
        pump()
    }

    func replaceAll() {
        for job in jobs where job.state == .asking { replace(job.id) }
    }

    func cancel(_ id: UUID) {
        let wasRunning = running?.id == id
        jobs.removeAll { $0.id == id }
        if wasRunning { kill() }
    }

    func dismiss(_ id: UUID) {
        if running?.id != id { jobs.removeAll { $0.id == id } }
    }

    /// Ends every job for a book, running or queued, and leaves the folder tidy.
    /// `source` also catches a queued job whose book isn't known yet.
    func stop(book id: String, source: String? = nil) async {
        // A running job that hasn't named its book yet might be this one.
        let end = Date.now.addingTimeInterval(10)
        while let r = running, let i = index(r.id), jobs[i].bookID == nil, jobs[i].state != .waiting, Date.now < end {
            try? await Task.sleep(for: .milliseconds(20))
        }
        let theirs = jobs.filter { $0.bookID == id || (source != nil && $0.file.resolvingSymlinksInPath().path == source) }
        jobs.removeAll { job in theirs.contains { $0.id == job.id } }
        if let r = running, theirs.contains(where: { $0.id == r.id }) {
            r.process.terminate()
            await exit(of: r.id)
            await tidy()
        }
    }

    /// On quit: nothing may outlive the app.
    func stopAll() {
        paused = true
        if let r = running {
            r.process.terminate()
            r.process.waitUntilExit()
            // It may have finished just as the app quit. Then it's done, not to be asked about at the next launch.
            let finished = r.process.terminationReason == .exit && r.process.terminationStatus == 0
            if finished, let i = index(r.id) { jobs[i].state = .done }
            runTool(["tidy"])?.waitUntilExit()
        }
        onJobs = nil  // the rest aren't finished, only gone
        jobs.removeAll()
        running = nil
    }

    /// Before the library folder changes: whatever isn't finished goes back in the queue, to be built in the new one.
    /// Each gets a new id, so nothing the old process still has to say is heard.
    func restart() {
        // Waiting for a process runs the main loop, which would start the next job before the folder has changed.
        paused = true
        let old = running
        if let old, old.replace { replacing.insert(old.id) }
        jobs = jobs.map { job in
            guard job.unfinished else { return job }
            let fresh = Job(id: UUID(), file: job.file, title: nil, bookID: nil, state: .waiting, watched: job.watched)
            if replacing.remove(job.id) != nil { replacing.insert(fresh.id) }
            return fresh
        }
        if let old {
            replacing.remove(old.id)
            old.process.terminate()
            old.process.waitUntilExit()
            runTool(["tidy"])?.waitUntilExit()
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.paused = false
                self.pump()
            }
        }
    }

    /// Clears what an import that died left behind. Safe at any time: it leaves a live import's files alone.
    func tidy() async {
        guard let process = runTool(["tidy"]) else { return }
        await Task.detached { process.waitUntilExit() }.value
    }

    /// Returns once that job's process has been reaped (at once if it has).
    private func exit(of id: UUID) async {
        guard running?.id == id else { return }
        await withCheckedContinuation { exitWaiters.append($0) }
    }

    // MARK: Running

    private func index(_ id: UUID) -> Int? { jobs.firstIndex { $0.id == id } }

    private func runTool(_ arguments: [String], output: Pipe? = nil) -> Process? {
        guard let tool = Self.tool else { return nil }
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        if let home { process.environment = ProcessInfo.processInfo.environment.merging(["ASTERIA_HOME": home.path]) { $1 } }
        process.qualityOfService = .utility
        process.standardOutput = output ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return (try? process.run()) == nil ? nil : process
    }

    private func pump() {
        guard !paused, running == nil, let job = jobs.first(where: { $0.state == .waiting }), let i = index(job.id) else { return }
        let pipe = Pipe()
        let replace = replacing.remove(job.id) != nil
        let flags = replace ? [] : ["--no-replace"]
        guard let process = runTool(["import", "--porcelain"] + flags + [job.file.path], output: pipe) else {
            jobs[i].state = .failed("The importer couldn't start.")
            return pump()
        }
        jobs[i].state = .working(0)
        running = (job.id, process, replace)
        let (id, handle) = (job.id, pipe.fileHandleForReading)
        // Reading blocks, so it happens off the main thread. Each line comes back in order.
        DispatchQueue.global(qos: .utility).async { [self] in
            var pending = Data()
            // availableData returns what has arrived; read(upToCount:) would wait for a full buffer.
            while case let data = handle.availableData, !data.isEmpty {
                pending.append(data)
                while let newline = pending.firstIndex(of: 10) {
                    let line = String(decoding: pending[..<newline], as: UTF8.self)
                    pending.removeSubrange(...newline)
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.heard(line, id) } }
                }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.exited(id) } }
        }
    }

    private func heard(_ line: String, _ id: UUID) {
        guard let i = index(id), let space = line.firstIndex(of: " ") else { return }
        let rest = String(line[line.index(after: space)...])
        let parts = rest.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        switch line[..<space] {
        case "book":
            jobs[i].bookID = parts[0]
            jobs[i].title = parts.count > 1 ? parts[1] : nil
        case "progress":
            if case .working(let was) = jobs[i].state, let n = Double(rest) { jobs[i].state = .working(max(was, n / 100)) }
        case "exists": jobs[i].state = .asking
        case "failed": jobs[i].state = .failed(rest)
        case "done":
            jobs[i].state = .done
            jobs[i].bookID = parts[0]
            Task {
                try? await Task.sleep(for: .seconds(doneSeconds))
                dismiss(id)
            }
            onDone?(parts[0])
        default: break
        }
    }

    private func exited(_ id: UUID) {
        running = nil
        // A job that is waiting again was sent back by Replace while this run was ending; that's not a failure.
        if let i = index(id), case .working = jobs[i].state { jobs[i].state = .failed("The import stopped unexpectedly.") }
        let waiters = exitWaiters
        exitWaiters = []
        waiters.forEach { $0.resume() }
        pump()
    }

    /// A cancelled job dies mid-write, so what it left is tidied once it's gone.
    private func kill() {
        guard let r = running else { return }
        r.process.terminate()
        Task {
            await exit(of: r.id)
            await tidy()
        }
    }
}
