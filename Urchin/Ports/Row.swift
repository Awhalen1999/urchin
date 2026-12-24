import Foundation

/// A line in the panel: a server that's up, one the user saved, or both.
nonisolated struct Row: Identifiable, Equatable, Sendable {
    let server: Server?
    let saved: SavedServer?

    var id: String { saved?.id.uuidString ?? "\(server!.port)" }
    var name: String { saved?.name ?? server!.name }
    var isDev: Bool { server?.isDev ?? true }

    static func rows(servers: [Server], saved: [SavedServer]) -> [Row] {
        var left = saved
        func best(_ server: Server) -> Int { saved.map { fit($0, server) }.max() ?? 0 }
        // The best fit takes its place first, whatever order the scan found them in.
        var rows = servers.sorted { (best($0), $1.port) > (best($1), $0.port) }.map { server in
            let mine = left.filter { fit($0, server) > 0 }.max { fit($0, server) < fit($1, server) }
            left.removeAll { $0.id == mine?.id }
            return Row(server: server, saved: mine)
        }
        rows += left.map { Row(server: nil, saved: $0) }
        return rows.sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.server?.port ?? 0 < b.server?.port ?? 0 : order == .orderedAscending
        }
    }

    /// Zero is no fit. The one Urchin started wins, then the closest folder, then the script. A worktree
    /// inside it is its own project.
    private static func fit(_ saved: SavedServer, _ server: Server) -> Int {
        if let started = server.main.saved { return started == saved.id ? .max : 0 }
        guard let project = server.project, isInside(saved.folder, project.path),
              isInside(server.main.cwd, saved.folder) else { return 0 }
        return saved.folder.count * 2 + (server.main.script.map(saved.command.contains) == true ? 1 : 0)
    }

    private static func isInside(_ path: String, _ folder: String) -> Bool {
        "\(path)/".hasPrefix("\(folder)/")
    }
}
