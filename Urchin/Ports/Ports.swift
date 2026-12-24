import AppKit

/// What's running, what the user saved, and what's being started or stopped.
@Observable final class Ports {
    enum Activity: Equatable {
        case starting(pid_t, since: Date)
        case didntStart
        case folderNotFound
        /// `signal` is the last one sent.
        case stopping(since: Date, signal: Int32, thenStart: Bool)
        case didntStop

        var isBusy: Bool {
            switch self {
            case .starting, .stopping: true
            case .didntStart, .folderNotFound, .didntStop: false
            }
        }

        var isStopping: Bool {
            if case .stopping = self { true } else { false }
        }

        var words: String {
            switch self {
            case .starting: "Starting…"
            case .didntStart: "Didn’t start"
            case .folderNotFound: "Folder not found"
            case .stopping: "Stopping…"
            case .didntStop: "Didn’t stop"
            }
        }
    }

    private(set) var servers: [Server] = []
    private(set) var activity: [Row.ID: Activity] = [:]
    /// The rows in Running. One that's starting or stopping stays where it is until that's done, so a
    /// restart never leaves and comes back.
    private(set) var running: Set<Row.ID> = []
    var saved: [SavedServer] {
        didSet {
            guard saved != oldValue else { return }
            store()
            settle()
        }
    }

    var rows: [Row] { Row.rows(servers: servers, saved: saved) }
    var devCount: Int { servers.count(where: \.isDev) }

    /// A double-click's second click comes within this, and isn't meant for what's under it by then.
    private static let doubleClick: TimeInterval = 0.5

    private let file: URL?
    private let processes: () -> [Proc]
    private let signal: (pid_t, Int32) -> Void
    private let launch: (SavedServer, @escaping @Sendable (pid_t) -> Void) throws -> pid_t
    private var loop: Task<Void, Never>?

    init(file: URL? = nil,
         processes: @escaping () -> [Proc] = Scan.processes,
         signal: @escaping (pid_t, Int32) -> Void = { _ = kill($0, $1) },
         launch: @escaping (SavedServer, @escaping @Sendable (pid_t) -> Void) throws -> pid_t = { try $0.launch(onExit: $1) }) {
        self.file = file
        self.processes = processes
        self.signal = signal
        self.launch = launch
        saved = file.map(Self.read) ?? []
    }

    func watch() {
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled {
                refresh(await Task.detached { Server.servers(from: Scan.listeners()) }.value, at: .now)
                let isBusy = activity.values.contains(where: \.isBusy)
                try? await Task.sleep(for: isBusy ? .milliseconds(250) : .seconds(2), tolerance: .milliseconds(100))
            }
        }
    }

    /// Stop waits a full second even when the ports close at once, to catch a loop that brings the
    /// server straight back.
    func refresh(_ servers: [Server], at now: Date) {
        if servers != self.servers { self.servers = servers }
        let rows = rows
        for (id, current) in activity {
            let row = rows.first { $0.id == id }
            let isRunning = row?.server != nil
            switch current {
            case .starting(_, let since):
                // Its row moves once it's up, which puts another under the pointer.
                if row == nil || isRunning && now.timeIntervalSince(since) > Self.doubleClick { activity[id] = nil }
            case .didntStart, .folderNotFound:
                if isRunning { activity[id] = nil }
            case .didntStop:
                if !isRunning { activity[id] = nil }
            case .stopping(let since, let signal, let thenStart):
                let elapsed = now.timeIntervalSince(since)
                if isRunning, elapsed >= 3 {
                    activity[id] = .didntStop
                } else if let server = row?.server, elapsed >= 1, signal == SIGINT {
                    send(SIGTERM, to: server.pids)
                    activity[id] = .stopping(since: since, signal: SIGTERM, thenStart: thenStart)
                } else if !isRunning, elapsed >= 1 {
                    activity[id] = nil
                    if thenStart, let saved = row?.saved { start(saved, at: now) }
                }
            }
        }
        settle()
    }

    private func settle() {
        let running = Set(rows.filter { row in
            row.isDev && (activity[row.id]?.isBusy == true ? self.running.contains(row.id) : row.server != nil)
        }.map(\.id))
        if running != self.running { self.running = running }
    }

    /// What went wrong is shown until the panel closes.
    func clearFailures() {
        activity = activity.filter(\.value.isBusy)
    }

    /// Ending before it opens a port, it didn't start. Or just after: a second Next.js in one folder
    /// opens one before it gives up.
    func start(_ saved: SavedServer, at now: Date = .now) {
        let id = saved.id.uuidString
        let pid = try? launch(saved) { pid in
            Task { @MainActor in
                let wasStarting = self.activity[id] == .starting(pid, since: now)
                let wasJustUp = self.activity[id] == nil && Date.now.timeIntervalSince(now) < 10
                    && self.servers.contains { $0.main.saved == saved.id }
                if wasStarting || wasJustUp { self.activity[id] = .didntStart }
            }
        }
        if let pid {
            activity[id] = .starting(pid, since: now)
        } else {
            activity[id] = saved.folderExists ? .didntStart : .folderNotFound
        }
        if loop != nil { watch() }
    }

    /// `SIGINT` to the whole command at once, as Ctrl-C does. `SIGTERM` first would hang uvicorn's
    /// reloader, so it comes a second later, for what ignores Ctrl-C.
    func stop(_ row: Row, force: Bool = false, thenStart: Bool = false, at now: Date = .now) {
        guard row.isDev else { return }
        let signal = force ? SIGKILL : SIGINT
        switch activity[row.id] {
        case .stopping:
            return
        case .starting(let pid, let since):
            // Stop appears where Start was clicked.
            guard now.timeIntervalSince(since) > Self.doubleClick else { return }
            send(signal, to: [pid])
        default:
            if let server = row.server { send(signal, to: server.pids) }
        }
        activity[row.id] = .stopping(since: now, signal: signal, thenStart: thenStart)
        if loop != nil { watch() }
    }

    /// Returns the first, to show in the window.
    func add(_ folders: [URL]) -> SavedServer.ID? {
        let found = folders.flatMap { SavedServer.found(in: $0.path) }
        saved += found.filter { new in !saved.contains { $0.folder == new.folder } }
        sortSaved()
        return saved.first { server in found.contains { $0.folder == server.folder } }?.id
    }

    /// Without a script to name, the command is a guess, and it's returned for the user to check.
    func add(_ server: Server) -> SavedServer.ID? {
        let main = server.main
        let script = main.script.flatMap { SavedServer.scripts(in: main.cwd).contains($0) ? $0 : nil }
        var new = SavedServer(folder: main.cwd)
        new.id = main.saved ?? new.id
        new.command = script.map { SavedServer.command($0, in: main.cwd) } ?? processes().command(of: server) ?? ""
        saved.append(new)
        sortSaved()
        return script == nil ? new.id : nil
    }

    /// An edit clears what went wrong before it.
    func update(_ server: SavedServer) {
        guard let index = saved.firstIndex(where: { $0.id == server.id }) else { return }
        saved[index] = server
        let id = server.id.uuidString
        if activity[id]?.isBusy == false { activity[id] = nil }
    }

    func remove(_ id: SavedServer.ID) {
        saved.removeAll { $0.id == id }
    }

    func sortSaved() {
        saved.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func open(_ server: Server) {
        NSWorkspace.shared.open(server.url)
    }

    func copy(_ server: Server) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(server.url.absoluteString, forType: .string)
    }

    func showInFinder(_ row: Row) {
        guard let folder = row.saved.map({ URL(filePath: $0.folder) }) ?? row.server?.project else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Only what Urchin started has a log.
    func hasLog(_ row: Row) -> Bool {
        guard let saved = row.saved, row.server == nil || row.server?.main.saved == saved.id else { return false }
        return FileManager.default.fileExists(atPath: saved.log.path)
    }

    func showLog(_ saved: SavedServer) {
        NSWorkspace.shared.open(saved.log)
    }

    private func send(_ signal: Int32, to pids: [pid_t]) {
        for pid in processes().stopTargets(for: pids) where pid > 1 {
            self.signal(pid, signal)
        }
    }

    /// A file it can't read is set aside, never written over.
    private static func read(_ file: URL) -> [SavedServer] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        if let saved = try? JSONDecoder().decode([SavedServer].self, from: data) { return saved }
        try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(UUID().uuidString)"))
        return []
    }

    private func store() {
        guard let file else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(saved).write(to: file, options: .atomic)
    }
}
