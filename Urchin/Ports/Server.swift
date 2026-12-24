import Foundation

/// A command and every port it listens on. One that Urchin started may have none, like `docker compose up`:
/// its containers' ports are Docker's.
nonisolated struct Server: Equatable, Sendable {
    /// A click opens the first.
    let ports: [UInt16]
    let pids: [pid_t]
    /// Its oldest process that listens, or else its oldest.
    let main: Listener
    /// The one it was started for.
    let saved: SavedServer.ID?
    /// An other port has none.
    let project: URL?

    var id: String { saved?.uuidString ?? "\(ports[0])" }
    var port: UInt16? { ports.first }
    var isDev: Bool { project != nil }
    var url: URL? { port.flatMap { URL(string: "http://localhost:\($0)") } }

    /// A dev server's project, or else the app ("Discord", not "Discord Helper (Renderer)"), the MCP
    /// server or the process.
    var name: String {
        if let project { return project.lastPathComponent }
        let app = main.path.split(separator: "/").first { $0.hasSuffix(".app") }
        return app.map { String($0.dropLast(4)) } ?? main.mcp ?? main.name
    }

    /// An other port that's macOS's own, like Control Center's.
    var isMacOS: Bool {
        !isDev && !main.path.hasPrefix("/usr/local/")
            && ["/System/", "/usr/", "/bin/", "/sbin/", "/Library/Apple/"].contains(where: main.path.hasPrefix)
    }

    /// How long it's been running, in its largest unit: "just now" under a minute, then
    /// "14 minutes", "2 hours", "3 days".
    func age(at now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(main.start))
        guard seconds >= 60 else { return "just now" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide,
                                                          maximumUnitCount: 1, fractionalPart: .hide(rounded: .down)))
    }

    /// One server per command. The debugger's port comes last, and the ones above 49151, which macOS
    /// hands out to anything that asks, only count when there's no other.
    static func servers(from listeners: [Listener], home: String = NSHomeDirectory()) -> [Server] {
        var groups: [[Listener]] = []
        for listener in listeners {
            let joined = groups.filter { $0.contains { sameCommand($0, listener) } }.flatMap { $0 }
            groups.removeAll { $0.contains { sameCommand($0, listener) } }
            groups.append(joined + [listener])
        }
        return groups.map { group in
            let main = group.min {
                ($0.port == nil ? 1 : 0, $0.start, $0.pid, $0.port ?? 0) < ($1.port == nil ? 1 : 0, $1.start, $1.pid, $1.port ?? 0)
            }!
            let isDebugger = { (port: UInt16) in (9229...9239).contains(port) ? 1 : 0 }
            let all = Set(group.compactMap(\.port)).sorted { (isDebugger($0), $0) < (isDebugger($1), $1) }
            let usual = all.filter { $0 <= 49151 }
            let ports = usual.isEmpty ? all : usual
            let saved = group.lazy.compactMap(\.saved).first
            let isDev = saved != nil || isDev(main, port: ports.first ?? 0, home: home)
            return Server(ports: ports, pids: Set(group.map(\.pid)).sorted(), main: main, saved: saved,
                          project: isDev ? project(of: main.cwd, home: home) : nil)
        }
    }

    /// A parent and what it runs, like wrangler's workers, are one only in the same process group: an agent
    /// gives what it runs a group of its own. Urchin does too, and macOS's own programs, like its Ruby, hide
    /// the label.
    private static func sameCommand(_ a: Listener, _ b: Listener) -> Bool {
        if a.pid == b.pid || a.port != nil && a.port == b.port { return true }
        if a.saved != nil || b.saved != nil, a.saved == b.saved || a.group == b.group { return true }
        return (a.pid == b.parent || b.pid == a.parent) && a.group == b.group && a.mcp == nil && b.mcp == nil
    }

    /// Below 1024 are system ports.
    private static func isDev(_ main: Listener, port: UInt16, home: String) -> Bool {
        main.mcp == nil && (1024...49151).contains(port) && main.cwd.hasPrefix(home + "/")
    }

    /// The nearest folder, going up, that holds a `.git` (a repository or a worktree), or else the
    /// folder itself.
    static func project(of folder: String, home: String = NSHomeDirectory()) -> URL {
        var parent = folder
        while parent != home, parent != "/" {
            if FileManager.default.fileExists(atPath: parent + "/.git") { return URL(filePath: parent) }
            parent = (parent as NSString).deletingLastPathComponent
        }
        return URL(filePath: folder)
    }
}

extension [Proc] {
    /// What Stop signals: the processes, what runs them, and everything those started. From each
    /// one it climbs to the parent while the parent is in the same process group and runs nothing
    /// else. That takes a watcher like nodemon or a package manager like pnpm, which would bring the
    /// server back or outlive it, and never the shell a terminal runs it from (each job has its own
    /// group), an agent running other things, or a sibling server under turbo.
    nonisolated func stopTargets(for pids: [pid_t]) -> Set<pid_t> {
        let byPID = Dictionary(map { ($0.pid, $0) }) { first, _ in first }
        let children = Dictionary(grouping: self, by: \.parent)
        // ponytail: an agent that runs a server in its own process group, and runs nothing else,
        // would be stopped with it. Claude Code gives each command its own session; guard by name
        // if an agent that doesn't turns up.
        var queue = pids.map { pid in
            var top = pid
            while let process = byPID[top], let parent = byPID[process.parent], parent.pid != top,
                  parent.group == process.group,
                  children[parent.pid, default: []].allSatisfy({ $0.pid == top || pids.contains($0.pid) }) {
                top = parent.pid
            }
            return top
        }
        var targets = Set<pid_t>()
        while let pid = queue.popLast() {
            if targets.insert(pid).inserted { queue += children[pid, default: []].map(\.pid) }
        }
        return targets
    }

    /// What was typed: "uv run uvicorn", not the Python inside it or the shell around it.
    nonisolated func command(of server: Server, arguments: (pid_t) -> [String] = Scan.arguments) -> String? {
        let targets = stopTargets(for: server.pids)
        return sequence(first: server.main.pid) { pid in first { $0.pid == pid }?.parent }
            .prefix(while: targets.contains)
            .map(arguments)
            .last { $0.first?.hasSuffix("sh") == false }?
            .joined(separator: " ")
    }
}
