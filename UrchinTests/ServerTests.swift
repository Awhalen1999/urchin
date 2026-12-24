import Foundation
import Testing
@testable import Urchin

/// Which servers are dev servers, how they're named, and one server per command.
final class ServerTests {
    let home = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID().uuidString)").path

    deinit { try? FileManager.default.removeItem(atPath: home) }

    /// Makes a folder in the home folder, with a `.git` folder, or a `.git` file as a worktree has.
    @discardableResult
    func folder(_ path: String, git: Bool = false, worktree: Bool = false) throws -> String {
        let folder = home + "/" + path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if git { try FileManager.default.createDirectory(atPath: folder + "/.git", withIntermediateDirectories: true) }
        if worktree { FileManager.default.createFile(atPath: folder + "/.git", contents: Data("gitdir: x".utf8)) }
        return folder
    }

    func servers(_ listeners: Listener...) -> [Server] {
        Server.servers(from: listeners, home: home)
    }

    @Test func aDevServerIsNamedByItsRepository() throws {
        let shop = try folder("dev/shop", git: true)
        let web = try folder("dev/shop/apps/web")
        let server = try #require(servers(listener(name: "Python", cwd: web)).first)
        #expect(server.isDev)
        #expect(server.name == "shop")
        #expect(server.main.name == "Python")
        #expect(server.project == URL(filePath: shop))
    }

    @Test func aWorktreeIsItsOwnProject() throws {
        try folder("dev/shop", git: true)
        let fix = try folder("dev/shop-fix", worktree: true)
        #expect(servers(listener(cwd: fix)).first?.name == "shop-fix")
    }

    @Test func withoutARepositoryTheWorkingFolderNamesIt() throws {
        let site = try folder("scratch/site")
        #expect(servers(listener(cwd: site)).first?.name == "site")
    }

    @Test func aRepositoryInTheHomeFolderIsNoProject() throws {
        try folder("", git: true)
        let notes = try folder("notes")
        #expect(servers(listener(cwd: notes)).first?.name == "notes")
    }

    @Test func aDevServerWorksInAProjectAndListensOn1024To49151() throws {
        let app = try folder("dev/app", git: true)
        #expect(servers(listener(port: 1024, cwd: app)).first?.isDev == true)
        #expect(servers(listener(port: 49151, cwd: app)).first?.isDev == true)
        #expect(servers(listener(port: 53, cwd: app)).first?.isDev == false)
        #expect(servers(listener(port: 49152, cwd: app)).first?.isDev == false)
        #expect(servers(listener(cwd: home)).first?.isDev == false)
        #expect(servers(listener(cwd: "/")).first?.isDev == false)
        #expect(servers(listener(cwd: home + "-other/app")).first?.isDev == false)
    }

    @Test func oneServerPerCommand() throws {
        let app = try folder("dev/app", git: true)
        let api = try folder("dev/api", git: true)
        let all = servers(
            // IPv4 and IPv6, and a debugger port.
            listener(pid: 10, port: 9777, cwd: app), listener(pid: 10, port: 9777, cwd: app),
            listener(pid: 10, port: 9229, cwd: app),
            // A reloader and the worker it hands its socket to.
            listener(pid: 21, port: 8000, cwd: api, start: 5), listener(pid: 20, port: 8000, cwd: api, start: 1),
            // A second server in the same project.
            listener(pid: 30, port: 4000, cwd: app))
        #expect(all.map(\.ports) == [[9777, 9229], [8000], [4000]])
        #expect(all[1].pids == [20, 21])
        #expect(all[1].main.start == Date(timeIntervalSince1970: 1))
    }

    @Test func wranglerAndTheProcessesItRunsAreOneServer() throws {
        let worker = try folder("dev/worker", git: true)
        let all = servers(
            listener(pid: 50, parent: 1, group: 49, port: 62868, cwd: worker),
            listener(pid: 51, parent: 50, group: 49, port: 8787, name: "workerd", cwd: worker, start: 1),
            listener(pid: 51, parent: 50, group: 49, port: 62870, name: "workerd", cwd: worker, start: 1))
        #expect(all.map(\.ports) == [[8787]])
        #expect(all.first?.pids == [50, 51])
        #expect(all.first?.isDev == true)
    }

    @Test func anAgentIsNeverPartOfTheServerItRuns() throws {
        let app = try folder("dev/app", git: true)
        // It listens and works in the project too, and gives what it runs a group of its own.
        let all = servers(listener(pid: 40, group: 40, port: 51000, name: "claude", cwd: app),
                          listener(pid: 41, parent: 40, group: 41, port: 3000, cwd: app),
                          listener(pid: 42, parent: 40, group: 40, port: 8931, name: "some-mcp", cwd: app))
        #expect(all.map(\.pids) == [[40], [41], [42]])
        #expect(all.map(\.isDev) == [false, true, false])
    }

    @Test func nothingChangesWhenPortsAreReadInAnotherOrder() throws {
        let app = try folder("app")
        let one = listener(port: 3000, cwd: app), two = listener(port: 3001, cwd: app)
        #expect(servers(one, two) == servers(two, one))
    }

    @Test func whatUrchinStartedIsOneDevServerWhateverItsPorts() throws {
        let app = try folder("dev/app", git: true)
        let id = UUID()
        let all = servers(listener(pid: 1, port: 60123, saved: id, cwd: app), listener(pid: 2, port: 60124, saved: id, cwd: app))
        #expect(all.map(\.ports) == [[60123, 60124]])
        #expect(all.first?.isDev == true)
        // macOS's own programs hide the label, and npm has no port.
        let ruby = servers(listener(pid: 1, group: 1, port: nil, name: "npm", saved: id, cwd: app),
                           listener(pid: 3, parent: 2, group: 1, port: 4000, name: "ruby", cwd: app, start: 1))
        #expect(ruby.map(\.ports) == [[4000]])
        #expect(ruby.first?.saved == id && ruby.first?.main.name == "ruby")
    }

    @Test func anOtherPortIsNamedByItsAppAndSaysIfItsMacOS() {
        let discord = "/Applications/Discord.app/Contents/Frameworks/Discord Helper (Renderer).app/Contents/MacOS/Discord Helper (Renderer)"
        let others = servers(
            listener(pid: 1, port: 6463, path: discord, cwd: "/"),
            listener(pid: 2, port: 7000, name: "rapportd", path: "/usr/libexec/rapportd", cwd: "/"),
            listener(pid: 3, port: 5432, name: "postgres", path: "/opt/homebrew/opt/postgresql@17/bin/postgres", cwd: "/"),
            listener(pid: 4, port: 3001, name: "node", path: "/usr/local/bin/node", cwd: "/"),
            listener(pid: 5, port: 5000, path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", cwd: "/"))
        #expect(others.map(\.name) == ["Discord", "rapportd", "postgres", "node", "ControlCenter"])
        #expect(others.map(\.isMacOS) == [false, true, false, false, true])
    }

    @Test func howLongItsBeenRunning() {
        let server = Server(ports: [3000], pids: [1], main: listener(cwd: "/"), saved: nil, project: nil)
        let at = { Date(timeIntervalSince1970: $0) }
        #expect(server.age(at: at(59)) == "just now")
        #expect(server.age(at: at(60)) == "1 minute")
        #expect(server.age(at: at(7199)) == "1 hour")
        #expect(server.age(at: at(3 * 86400 + 5000)) == "3 days")
    }
}

func listener(pid: pid_t = 1, parent: pid_t = 0, group: pid_t = 0, port: UInt16? = 3000, name: String = "node",
              script: String? = nil, saved: UUID? = nil, path: String = "/opt/homebrew/bin/node", cwd: String,
              start: TimeInterval = 0) -> Listener {
    Listener(pid: pid, parent: parent, group: group, port: port, arguments: [name], script: script, saved: saved,
             path: path, cwd: cwd, start: Date(timeIntervalSince1970: start))
}
