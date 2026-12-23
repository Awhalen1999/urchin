import AppKit

/// The servers listening now, and the ones being stopped. It looks every 2 seconds, and every
/// quarter second while a Stop is under way, so a stopped row goes as soon as its ports close.
@Observable final class Ports {
    enum Stop: Equatable {
        /// Signalled at `since`; `signal` is the last one sent.
        case stopping(since: Date, signal: Int32)
        case didntStop
    }

    private(set) var servers: [Server] = []
    /// By the port of the server being stopped.
    private(set) var stops: [UInt16: Stop] = [:]

    private let processes: () -> [Proc]
    private let signal: (pid_t, Int32) -> Void
    private var loop: Task<Void, Never>?

    init(processes: @escaping () -> [Proc] = Scan.processes,
         signal: @escaping (pid_t, Int32) -> Void = { _ = kill($0, $1) }) {
        self.processes = processes
        self.signal = signal
    }

    func start() {
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled {
                let home = NSHomeDirectory()
                refresh(await Task.detached { Server.servers(from: Scan.listeners(), home: home) }.value, at: .now)
                try? await Task.sleep(for: stops.isEmpty ? .seconds(2) : .milliseconds(250), tolerance: .milliseconds(100))
            }
        }
    }

    /// A Stop is done when the server's ports close and stay closed through the first second, so
    /// a loop that brings the server straight back is caught. Listening a second after Ctrl-C, it
    /// gets `SIGTERM`; listening after 3 seconds, it didn't stop.
    func refresh(_ servers: [Server], at now: Date) {
        if servers != self.servers { self.servers = servers }
        var stops: [UInt16: Stop] = [:]
        for (port, stop) in self.stops {
            let server = servers.first { $0.ports.contains(port) }
            switch stop {
            case .didntStop:
                if server != nil { stops[port] = stop }
            case .stopping(let since, let signal):
                let elapsed = now.timeIntervalSince(since)
                if server != nil, elapsed >= 3 {
                    stops[port] = .didntStop
                } else if let server, elapsed >= 1, signal == SIGINT {
                    send(SIGTERM, to: server)
                    stops[port] = .stopping(since: since, signal: SIGTERM)
                } else if server != nil || elapsed < 1 {
                    stops[port] = stop
                }
            }
        }
        if stops != self.stops { self.stops = stops }
    }

    /// Stop is Ctrl-C: `SIGINT` to the server's whole command at once. Supervisors like uv and
    /// nodemon expect exactly that; a second signal on top of theirs can hang uvicorn's reloader.
    /// A command a script ran in the background ignores Ctrl-C, so it gets `SIGTERM` a second
    /// later. Force Stop sends `SIGKILL`. Other ports never stop: what holds them would start
    /// them straight back, or break.
    func stop(_ server: Server, force: Bool = false, at now: Date = .now) {
        guard server.isDev else { return }
        let signal = force ? SIGKILL : SIGINT
        send(signal, to: server)
        stops[server.port] = .stopping(since: now, signal: signal)
        if loop != nil { start() }
    }

    func open(_ server: Server) {
        NSWorkspace.shared.open(server.url)
    }

    func copy(_ server: Server) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(server.url.absoluteString, forType: .string)
    }

    func showInFinder(_ server: Server) {
        guard let project = server.project else { return }
        NSWorkspace.shared.activateFileViewerSelecting([project])
    }

    private func send(_ signal: Int32, to server: Server) {
        for pid in server.stopTargets(in: processes()) where pid > 1 {
            self.signal(pid, signal)
        }
    }
}
