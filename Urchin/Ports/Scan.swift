import Darwin
import Foundation

/// A process and a TCP port it's listening on.
nonisolated struct Listener: Equatable, Sendable {
    let pid: pid_t
    let parent: pid_t
    let group: pid_t
    /// A command Urchin started has none until it opens one, and some never do.
    let port: UInt16?
    let arguments: [String]
    /// The package.json script that ran it.
    let script: String?
    /// The saved server it was started for.
    let saved: UUID?
    /// The executable.
    let path: String
    /// The working folder.
    let cwd: String
    let start: Date

    /// What it was started as: "claude", where the executable is named for its version. It stops at a
    /// space or colon, so a process that retitles itself ("next-server (v15.1.0)") keeps its plain name.
    var name: String {
        String(URL(filePath: arguments.first ?? path).lastPathComponent.prefix { $0 != " " && $0 != ":" })
    }

    /// An MCP server's name: "firefox-devtools-mcp".
    var mcp: String? {
        arguments.prefix(3).map { URL(filePath: $0).lastPathComponent }.first { $0.contains("mcp") }
    }
}

/// A process, its parent and its process group.
nonisolated struct Proc: Equatable, Sendable {
    let pid: pid_t
    let parent: pid_t
    let group: pid_t
}

/// Reads what's running through libproc. The user's own processes need no permission;
/// other users' can't be read, and are left out.
nonisolated enum Scan {
    static func listeners() -> [Listener] {
        pids().flatMap { pid -> [Listener] in
            let ports = listeningPorts(pid)
            guard !ports.isEmpty || writesToLog(pid), let info = info(pid) else { return [] }
            let path = executable(pid)
            let (arguments, environment) = command(pid)
            let start = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
            let cwd = cwd(pid) ?? "/"
            // One a command left behind on purpose, like Colima's, isn't part of it: Ctrl-C wouldn't end it.
            let isDaemon = info.pbi_ppid == 1 && getsid(pid) == pid
            let saved = isDaemon ? nil : environment[SavedServer.label].flatMap(UUID.init)
            guard !ports.isEmpty || saved != nil else { return [] }
            return (ports.isEmpty ? [nil] : ports.map(Optional.init)).map {
                Listener(pid: pid, parent: pid_t(info.pbi_ppid), group: pid_t(info.pbi_pgid), port: $0,
                         arguments: arguments, script: environment["npm_lifecycle_event"],
                         saved: saved, path: path, cwd: cwd, start: start)
            }
        }
    }

    static func processes() -> [Proc] {
        pids().compactMap { pid in
            info(pid).map { Proc(pid: pid, parent: pid_t($0.pbi_ppid), group: pid_t($0.pbi_pgid)) }
        }
    }

    static func arguments(_ pid: pid_t) -> [String] { command(pid).arguments }

    private static func pids() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        return Array(pids.prefix(Int(max(count, 0))))
    }

    private static func info(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    /// IPv4 and IPv6 on one port count once.
    private static func listeningPorts(_ pid: pid_t) -> Set<UInt16> {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let filled = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, size) }
        var ports = Set<UInt16>()
        for fd in fds.prefix(Int(max(filled, 0)) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var socket = socket_fdinfo()
            let socketSize = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &socket, socketSize) == socketSize,
                  socket.psi.soi_kind == Int32(SOCKINFO_TCP),
                  socket.psi.soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN else { continue }
            ports.insert(UInt16(bigEndian: UInt16(truncatingIfNeeded: socket.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport)))
        }
        return ports
    }

    private static func writesToLog(_ pid: pid_t) -> Bool {
        [STDOUT_FILENO, STDERR_FILENO].contains { fd in
            var file = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            return proc_pidfdinfo(pid, fd, PROC_PIDFDVNODEPATHINFO, &file, size) == size
                && string(file.pvip.vip_path).hasPrefix(SavedServer.logs.path + "/")
        }
    }

    private static func executable(_ pid: pid_t) -> String {
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &path, UInt32(path.count))
        return String(decoding: path.prefix(Int(max(length, 0))), as: UTF8.self)
    }

    private static func cwd(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return string(info.pvi_cdir.vip_path)
    }

    /// C's fixed-size strings come to Swift as tuples.
    private static func string<Characters>(_ characters: Characters) -> String {
        withUnsafeBytes(of: characters) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// A process's arguments and environment. macOS hides the environment of its own programs.
    private static func command(_ pid: pid_t) -> (arguments: [String], environment: [String: String]) {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return ([], [:]) }
        var buffer = [UInt8](repeating: 0, count: size)
        let countSize = MemoryLayout<Int32>.size
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > countSize else { return ([], [:]) }
        // The argument count, the executable's path, padding, then the arguments and the environment,
        // each ending in a zero.
        let count = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        let fields = buffer[countSize..<size].drop { $0 != 0 }.drop { $0 == 0 }
            .split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        let variables = fields.dropFirst(count).map { $0.split(separator: "=", maxSplits: 1).map(String.init) }
        return (fields.prefix(count).filter { !$0.isEmpty },
                Dictionary(variables.filter { $0.count == 2 }.map { ($0[0], $0[1]) }) { first, _ in first })
    }
}
