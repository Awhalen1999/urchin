import AppKit

/// What's running, what the user saved, and what's being started or stopped.
@Observable final class Ports {
    enum Activity: Equatable {
        case starting(pid_t, since: Date)
        case didntStart
        /// It ended, without an error, before it opened a port: `docker compose up -d`, or a build.
        case finished
        case folderNotFound
        /// `ports` are the server's, and `signal` is the last one sent.
        case stopping(ports: [UInt16], since: Date, signal: Int32, thenStart: Bool)
        case didntStop

        var isBusy: Bool {
            switch self {
            case .starting, .stopping: true
            case .didntStart, .finished, .folderNotFound, .didntStop: false
            }
        }

        var isProblem: Bool { !isBusy && self != .finished }

        var isStopping: Bool {
            if case .stopping = self { true } else { false }
        }

        var words: String {
            switch self {
            case .starting: "Starting…"
            case .didntStart: "Didn’t start"
            case .finished: "Finished"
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

    /// A double-click's second click comes within this, and isn't meant for what's under it by then.
    private static let doubleClick: TimeInterval = 0.5
    /// How long a command has to open a port before it's running without one. Docker gives a container as
    /// long to stop.
    private static let patience: TimeInterval = 10

    private let file: URL?
    private let processes: () -> [Proc]
    private let signal: (pid_t, Int32) -> Void
    private let launch: (SavedServer, @escaping SavedServer.OnExit) throws -> pid_t
    private var loop: Task<Void, Never>?
    /// How many of the panel and the window are open.
    private var viewers = 0

    init(file: URL? = nil,
         processes: @escaping () -> [Proc] = Scan.processes,
         signal: @escaping (pid_t, Int32) -> Void = { _ = kill($0, $1) },
         launch: @escaping (SavedServer, @escaping SavedServer.OnExit) throws -> pid_t = { try $0.launch(onExit: $1) }) {
        self.file = file
        self.processes = processes
        self.signal = signal
        self.launch = launch
        saved = file.map(Self.read) ?? []
    }

    /// Looks before it's drawn, so it never shows what was running last time.
    func opened() {
        viewers += 1
        refresh(Server.servers(from: Scan.listeners()), at: .now)
        watch()
    }

    func closed() {
        viewers -= 1
    }

    /// Looks while there's someone to see it, or until what's starting or stopping is done.
    private func watch() {
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled {
                refresh(await Task.detached { Server.servers(from: Scan.listeners()) }.value, at: .now)
                let isBusy = activity.values.contains(where: \.isBusy)
                if viewers == 0, !isBusy { return }
                try? await Task.sleep(for: isBusy ? .milliseconds(250) : .seconds(1), tolerance: .milliseconds(100))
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
                let wait = row?.server?.port == nil ? Self.patience : Self.doubleClick
                if row == nil || isRunning && now.timeIntervalSince(since) > wait { activity[id] = nil }
            case .didntStart, .finished, .folderNotFound:
                // Not what's left of a command that's ending.
                if row?.server?.port != nil { activity[id] = nil }
            case .didntStop:
                if !isRunning { activity[id] = nil }
            case .stopping(let ports, let since, let signal, let thenStart):
                // Not the row's server: once this one ends, that can be another in the same folder.
                let server = servers.first { $0.id == id || $0.ports.contains(where: ports.contains) }
                let elapsed = now.timeIntervalSince(since)
                // Without a port it may be tidying up, and a second signal would cut Docker short.
                let wait = server?.port == nil ? Self.patience : 0
                if server != nil, elapsed >= wait + 3 {
                    activity[id] = .didntStop
                } else if let server, elapsed >= wait + 1, signal == SIGINT {
                    send(SIGTERM, to: server.pids)
                    activity[id] = .stopping(ports: ports, since: since, signal: SIGTERM, thenStart: thenStart)
                } else if server == nil, elapsed >= 1 {
                    activity[id] = nil
                    if thenStart, let saved = row?.saved { start(saved, at: now) }
                }
            }
        }
        settle()
    }

    private func settle() {
        let running = Set(rows.filter { row in
            switch activity[row.id] {
            case .starting, .stopping: self.running.contains(row.id)
            case .didntStart, .finished, .folderNotFound: false
            case .didntStop, nil: row.isDev && row.server != nil
            }
        }.map(\.id))
        if running != self.running { self.running = running }
    }

    /// What went wrong is shown until the panel closes.
    func clearFailures() {
        activity = activity.filter(\.value.isBusy)
    }

    /// Ending with an error before it's up, it didn't start. Or just after: a second Next.js in one folder
    /// opens a port before it gives up.
    func start(_ saved: SavedServer, at now: Date = .now) {
        let id = saved.id.uuidString
        let pid = try? launch(saved) { pid, succeeded in
            Task { @MainActor in
                let wasStarting = self.activity[id] == .starting(pid, since: now)
                let wasJustUp = self.activity[id] == nil && Date.now.timeIntervalSince(now) < Self.patience
                    && self.servers.contains { $0.saved == saved.id }
                if wasStarting || wasJustUp { self.activity[id] = succeeded ? .finished : .didntStart }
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
        var ports: [UInt16] = []
        switch activity[row.id] {
        case .stopping:
            return
        case .starting(let pid, let since):
            // Stop appears where Start was clicked.
            guard now.timeIntervalSince(since) > Self.doubleClick else { return }
            send(signal, to: row.server?.pids ?? [pid])
        default:
            guard let server = row.server else { return }
            ports = server.ports
            send(signal, to: server.pids)
        }
        activity[row.id] = .stopping(ports: ports, since: now, signal: signal, thenStart: thenStart)
        if loop != nil { watch() }
    }

    /// A project that's already there is added again, for another command. A folder full of them only adds
    /// the new ones. Returns the first, to show in the window.
    func add(_ folders: [URL]) -> SavedServer.ID? {
        let found = folders.flatMap { SavedServer.found(in: $0.path) }
        let added = found.filter { new in
            folders.contains { $0.path == new.folder } || !saved.contains { $0.folder == new.folder }
        }.map { new in
            let used = saved.filter { $0.folder == new.folder }.map(\.command)
            var new = new
            new.command = SavedServer.commands(in: new.folder).first { !used.contains($0) } ?? ""
            return add(new)
        }
        sortSaved()
        return added.first ?? saved.first { server in found.contains { $0.folder == server.folder } }?.id
    }

    func duplicate(_ server: SavedServer) -> SavedServer.ID {
        var copy = server
        copy.id = UUID()
        return add(copy)
    }

    /// "shop", then "shop 2": a name of its own tells it apart, and gives it its own log.
    private func add(_ server: SavedServer) -> SavedServer.ID {
        let names = [server.name] + (2...).lazy.prefix(saved.count + 1).map { "\(server.name) \($0)" }
        var server = server
        server.name = names.first { name in !saved.contains { $0.name == name } }!
        saved.append(server)
        return server.id
    }

    /// Without a script to name, the command is a guess, and it's returned for the user to check.
    func add(_ server: Server) -> SavedServer.ID? {
        let main = server.main
        let script = main.script.flatMap { SavedServer.scripts(in: main.cwd).contains($0) ? $0 : nil }
        var new = SavedServer(folder: main.cwd)
        new.id = server.saved ?? new.id
        new.command = script.map { SavedServer.command($0, in: main.cwd) } ?? processes().command(of: server) ?? ""
        let id = add(new)
        sortSaved()
        return script == nil ? id : nil
    }

    /// An edit clears what went wrong before it.
    func update(_ server: SavedServer) {
        guard let index = saved.firstIndex(where: { $0.id == server.id }), saved[index] != server else { return }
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

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copy(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    func showInFinder(_ row: Row) {
        guard let folder = row.saved.map({ URL(filePath: $0.folder) }) ?? row.server?.project else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Only what Urchin started has a log.
    func hasLog(_ row: Row) -> Bool {
        guard let saved = row.saved, row.server == nil || row.server?.saved == saved.id else { return false }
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
