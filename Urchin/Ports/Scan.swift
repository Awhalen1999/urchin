import Darwin
import Foundation

/// A TCP port in the listening state, and the process holding it.
nonisolated struct Listener: Equatable, Sendable {
    let pid: pid_t
    let port: UInt16
    /// What the process was started as: "node", "python3".
    let name: String
    /// The executable.
    let path: String
    /// The working folder.
    let cwd: String
    let start: Date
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
            guard !ports.isEmpty, let info = info(pid) else { return [] }
            let path = executable(pid)
            let name = argument0(pid) ?? URL(filePath: path).lastPathComponent
            let start = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec))
            let cwd = cwd(pid) ?? "/"
            return ports.map { Listener(pid: pid, port: $0, name: name, path: path, cwd: cwd, start: start) }
        }
    }

    static func processes() -> [Proc] {
        pids().compactMap { pid in
            info(pid).map { Proc(pid: pid, parent: pid_t($0.pbi_ppid), group: pid_t($0.pbi_pgid)) }
        }
    }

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

    private static func executable(_ pid: pid_t) -> String {
        var path = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &path, UInt32(path.count))
        return String(decoding: path.prefix(Int(max(length, 0))), as: UTF8.self)
    }

    private static func cwd(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// The file name of the first argument, as typed: "claude", where the executable is named for its
    /// version. It stops at a space or colon, so a process that retitles itself
    /// ("next-server (v15.1.0)", "gunicorn: master") keeps its plain name.
    private static func argument0(_ pid: pid_t) -> String? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        // The argument count, the executable's path, padding, then the arguments, each ending in a zero.
        let fields = buffer[MemoryLayout<Int32>.size..<size].split(separator: 0)
        guard fields.count > 1 else { return nil }
        let name = URL(filePath: String(decoding: fields[1], as: UTF8.self)).lastPathComponent
            .prefix { $0 != " " && $0 != ":" }
        return name.isEmpty ? nil : String(name)
    }
}
