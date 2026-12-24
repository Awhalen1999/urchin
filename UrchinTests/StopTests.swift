import Foundation
import Testing
@testable import Urchin

/// What Stop ends, and Stop then Force Stop. Every process here is made up: no signal is sent.
struct StopTests {
    func server(_ pid: pid_t, port: UInt16 = 3000, dev: Bool = true) -> Server {
        Server(ports: [port], pids: [pid], main: listener(pid: pid, cwd: "/"), saved: nil,
               project: dev ? URL(filePath: "/Users/me/app") : nil)
    }

    func row(_ server: Server) -> Row { Row(server: server, saved: nil) }

    func proc(_ pid: pid_t, parent: pid_t, group: pid_t) -> Proc {
        Proc(pid: pid, parent: parent, group: group)
    }

    @Test func fromATerminalItEndsThePackageManagerNotTheShell() {
        // zsh runs `pnpm dev` as a job; vite starts esbuild.
        let table = [proc(10, parent: 1, group: 10), proc(20, parent: 10, group: 20), proc(21, parent: 20, group: 20),
                     proc(22, parent: 21, group: 20), proc(23, parent: 22, group: 20)]
        #expect(table.stopTargets(for: [22]) == [20, 21, 22, 23])
    }

    @Test func itEndsAWatcherSoItCantRestartTheServer() {
        // zsh runs `nodemon server.js` as a job.
        let table = [proc(10, parent: 1, group: 10), proc(30, parent: 10, group: 30), proc(31, parent: 30, group: 30)]
        #expect(table.stopTargets(for: [31]) == [30, 31])
    }

    @Test func itEndsAReloaderAndItsWorker() {
        // `uv run uvicorn --reload`: the reloader and its worker share the socket.
        let table = [proc(10, parent: 1, group: 10), proc(50, parent: 10, group: 50), proc(51, parent: 50, group: 50),
                     proc(52, parent: 51, group: 50), proc(53, parent: 51, group: 50)]
        #expect(table.stopTargets(for: [51, 52]) == [50, 51, 52, 53])
    }

    @Test func itNeverEndsTheAgentThatRanIt() {
        // An agent runs `bash -c 'npm run dev'` in its own group, beside an MCP server.
        let shared = [proc(40, parent: 10, group: 40), proc(41, parent: 40, group: 40), proc(42, parent: 41, group: 40),
                      proc(43, parent: 40, group: 40)]
        #expect(shared.stopTargets(for: [42]) == [41, 42])
        // Claude Code gives each command its own session.
        let own = [proc(40, parent: 10, group: 40), proc(44, parent: 40, group: 44)]
        #expect(own.stopTargets(for: [44]) == [44])
    }

    @Test func itNeverEndsASiblingServer() {
        // turbo runs web and api side by side.
        let table = [proc(60, parent: 10, group: 60), proc(61, parent: 60, group: 60), proc(62, parent: 61, group: 60),
                     proc(63, parent: 60, group: 60), proc(64, parent: 63, group: 60)]
        #expect(table.stopTargets(for: [62]) == [61, 62])
    }

    @Test func aServerIsAddedWithTheCommandThatWasTyped() {
        // Claude Code runs a shell, which runs uv, which runs Python.
        let table = [proc(9, parent: 1, group: 9), proc(10, parent: 9, group: 10), proc(11, parent: 10, group: 10),
                     proc(20, parent: 11, group: 10)]
        let arguments: [pid_t: [String]] = [9: ["claude"], 10: ["/bin/zsh", "-c", "uv run uvicorn main:app"],
                                            11: ["uv", "run", "uvicorn", "main:app"], 20: ["/a/Python", "uvicorn"]]
        #expect(table.command(of: server(20)) { arguments[$0]! } == "uv run uvicorn main:app")
    }

    @Test func stopThenForceStop() {
        var sent: [String] = []
        let ports = Ports(processes: { [proc(20, parent: 10, group: 20), proc(21, parent: 20, group: 20)] },
                          signal: { sent.append("\($1) \($0)") })
        let server = server(21)
        let start = Date(timeIntervalSince1970: 0)
        func signals(_ signal: Int32) -> Set<String> { ["\(signal) 20", "\(signal) 21"] }

        // Ctrl-C to the whole command.
        ports.refresh([server], at: start)
        ports.stop(row(server), at: start)
        #expect(Set(sent) == signals(SIGINT))
        #expect(ports.activity["3000"] == .stopping(ports: [3000], since: start, signal: SIGINT, thenStart: false))

        // Still listening a second later: it ignored Ctrl-C.
        sent = []
        ports.refresh([server], at: start + 0.9)
        #expect(sent.isEmpty)
        ports.refresh([server], at: start + 1)
        #expect(Set(sent) == signals(SIGTERM))
        sent = []
        ports.refresh([server], at: start + 2.9)
        #expect(sent.isEmpty)
        #expect(ports.activity["3000"] == .stopping(ports: [3000], since: start, signal: SIGTERM, thenStart: false))

        ports.refresh([server], at: start + 3)
        #expect(ports.activity["3000"] == .didntStop)

        ports.stop(row(server), force: true, at: start + 3)
        #expect(Set(sent) == signals(SIGKILL))
        sent = []
        ports.refresh([server], at: start + 4.5)
        #expect(sent.isEmpty)
        #expect(ports.activity["3000"] == .stopping(ports: [3000], since: start + 3, signal: SIGKILL, thenStart: false))

        // Its ports closed: the row goes.
        ports.refresh([], at: start + 4.7)
        #expect(ports.servers.isEmpty)
        #expect(ports.activity.isEmpty)
    }

    @Test func aStopThatWorksSendsNothingMore() {
        var sent: [Int32] = []
        let ports = Ports(processes: { [proc(20, parent: 10, group: 20)] }, signal: { _, signal in sent.append(signal) })
        let server = server(20)
        let start = Date(timeIntervalSince1970: 0)
        ports.refresh([server], at: start)
        ports.stop(row(server), at: start)
        ports.refresh([], at: start + 0.3)
        ports.refresh([], at: start + 1.5)
        #expect(sent == [SIGINT])
        #expect(ports.activity.isEmpty)
    }

    @Test func aServerThatComesBackWithinASecondIsStillStopped() {
        var sent: [Int32] = []
        var table = [proc(20, parent: 10, group: 20), proc(21, parent: 20, group: 20)]
        let ports = Ports(processes: { table }, signal: { _, signal in sent.append(signal) })
        let start = Date(timeIntervalSince1970: 0)
        ports.refresh([server(21)], at: start)
        ports.stop(row(server(21)), at: start)
        // A restart loop ignores the Ctrl-C its server handled, and starts it again.
        ports.refresh([], at: start + 0.25)
        table = [proc(20, parent: 10, group: 20), proc(22, parent: 20, group: 20)]
        ports.refresh([server(22)], at: start + 0.5)
        #expect(ports.activity["3000"] == .stopping(ports: [3000], since: start, signal: SIGINT, thenStart: false))
        ports.refresh([server(22)], at: start + 1)
        #expect(sent == [SIGINT, SIGINT, SIGTERM, SIGTERM])
        ports.refresh([], at: start + 1.25)
        #expect(ports.activity.isEmpty)
    }

    @Test func otherPortsNeverStop() {
        var sent: [pid_t] = []
        let ports = Ports(processes: { [proc(70, parent: 1, group: 70)] }, signal: { pid, _ in sent.append(pid) })
        let docker = server(70, port: 2375, dev: false)
        ports.refresh([docker], at: .now)
        ports.stop(row(docker))
        #expect(sent.isEmpty)
        #expect(ports.activity.isEmpty)
    }
}
