import Foundation
import Testing
@testable import Urchin

/// What the user saved: finding it in a folder, knowing it when it runs, and starting it.
final class SavedServerTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "saved-\(UUID().uuidString)").path

    deinit { try? FileManager.default.removeItem(atPath: root) }

    @discardableResult
    func project(_ path: String, scripts: String..., lockfile: String? = nil, git: Bool = false) throws -> String {
        let folder = "\(root)/\(path)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let package = ["scripts": Dictionary(uniqueKeysWithValues: scripts.map { ($0, "x") })]
        try JSONEncoder().encode(package).write(to: URL(filePath: "\(folder)/package.json"))
        if let lockfile { try Data().write(to: URL(filePath: "\(folder)/\(lockfile)")) }
        if git { try FileManager.default.createDirectory(atPath: "\(folder)/.git", withIntermediateDirectories: true) }
        return folder
    }

    @Test func aFolderAddsEveryProjectInIt() throws {
        try project("blog", scripts: "build", "dev", lockfile: "package-lock.json", git: true)
        try project("shop", scripts: "dev", lockfile: "pnpm-lock.yaml", git: true)
        // Its own lockfile makes it a project; without one it's part of shop.
        try project("shop/worker", scripts: "dev", lockfile: "yarn.lock")
        let cart = try project("shop/cart", scripts: "dev")
        try project("tool", scripts: "build")
        let found = SavedServer.found(in: root).sorted { $0.name < $1.name }
        #expect(found.map(\.name) == ["blog", "shop", "shop worker"])
        #expect(found.map(\.command) == ["npm run dev", "pnpm dev", "yarn dev"])
        // Picked itself, it's added, with its project's package manager.
        #expect(SavedServer.found(in: cart).map(\.command) == ["pnpm dev"])
    }

    @Test func aFolderWithNoDevScriptIsStillAdded() throws {
        #expect(SavedServer.found(in: try project("site", scripts: "build", "start")).map(\.command) == ["npm run start"])
        #expect(SavedServer.found(in: try project("api", scripts: "build")).map(\.command) == [""])
    }

    @Test func itSuggestsWhatAFolderWouldRun() throws {
        let shop = try project("shop", scripts: "build", "start", "dev:web", "dev", "predev", lockfile: "pnpm-lock.yaml")
        #expect(SavedServer.commands(in: shop) == ["pnpm dev", "pnpm dev:web", "pnpm start"])
        try Data().write(to: URL(filePath: "\(shop)/compose.yaml"))
        #expect(SavedServer.commands(in: shop) == ["pnpm dev", "docker compose up", "pnpm dev:web", "pnpm start"])
    }

    @Test func itSaysWhyACommandCantStart() async throws {
        let shop = try project("shop", scripts: "dev")
        func problem(_ command: String, in folder: String? = nil) async -> String? {
            await SavedServer(name: "shop", folder: folder ?? shop, command: command).problem()
        }
        #expect(await problem("ls") == nil)
        #expect(await problem("no-such-program dev") == "Command not found: no-such-program")
        #expect(await problem("ls", in: "\(root)/gone") == "Folder not found")
        // Nothing it can be sure of.
        #expect(await problem("") == nil)
        #expect(await problem("PORT=1 no-such-program") == nil)
        #expect(await problem("$(touch \(root)/ran)") == nil)
        #expect(!FileManager.default.fileExists(atPath: "\(root)/ran"))
    }

    func server(_ cwd: String, port: UInt16 = 3000, script: String? = nil, startedFor saved: UUID? = nil) -> Server {
        Server(ports: [port], pids: [1], main: listener(script: script, cwd: cwd), saved: saved,
               project: Server.project(of: cwd))
    }

    @Test func aRunningServerIsTheSavedOneItWorksIn() throws {
        let shop = SavedServer(name: "My shop", folder: try project("shop", git: true), command: "pnpm dev")
        let cart = SavedServer(name: "Cart", folder: try project("shop/cart"), command: "pnpm dev")
        let worktree = try project("shop/worktrees/fix", git: true)
        let rows = Row.rows(servers: [server(shop.folder + "/web", port: 1), server(cart.folder, port: 2), server(worktree, port: 3)],
                            saved: [shop, cart])
        #expect(rows.map(\.name) == ["Cart", "fix", "My shop"])
        #expect(rows.map(\.server?.port) == [2, 3, 1])
        #expect(rows.map(\.saved) == [cart, nil, shop])
    }

    @Test func twoInOneFolderAreToldApart() throws {
        let folder = try project("shop", git: true)
        let dev = SavedServer(name: "dev", folder: folder, command: "pnpm dev")
        let preview = SavedServer(name: "preview", folder: folder, command: "pnpm preview")
        let byScript = Row.rows(servers: [server(folder, script: "preview")], saved: [dev, preview])
        #expect(byScript.map { $0.server != nil } == [false, true])
        let byLabel = Row.rows(servers: [server(folder, script: "preview", startedFor: dev.id)], saved: [dev, preview])
        #expect(byLabel.map { $0.server != nil } == [true, false])
        // Whichever the scan finds first, "dev" is the one running its script.
        let both = [server(folder, port: 1), server(folder, port: 2, script: "dev:web")]
        for found in [both, both.reversed()] {
            #expect(Row.rows(servers: found, saved: [dev]).first { $0.saved == dev }?.server?.port == 2)
        }
        // Another script is another server, and what a container listens on is never Docker's folder.
        let docker = SavedServer(name: "db", folder: folder, command: "docker compose up")
        let other = Row.rows(servers: [server(folder, script: "storybook")], saved: [dev, docker])
        #expect(other.map(\.name) == ["db", "dev", "shop"])
        #expect(other.map { $0.server != nil } == [false, false, true])
        // A command of its own could have run any script.
        let make = SavedServer(name: "make", folder: folder, command: "make up")
        #expect(Row.rows(servers: [server(folder, script: "dev")], saved: [make]).map(\.saved) == [make])
        // A third one running is its own row.
        let all = Row.rows(servers: [1, 2, 3].map { server(folder, port: $0) }, saved: [dev, preview])
        #expect(all.map(\.name) == ["dev", "preview", "shop"])
    }

    @Test func startThenItOpensAPort() throws {
        let shop = SavedServer(name: "shop", folder: try project("shop", git: true), command: "pnpm dev")
        let ports = Ports(launch: { _, _ in 20 })
        ports.saved = [shop]
        let id = shop.id.uuidString
        let start = Date(timeIntervalSince1970: 0)
        ports.start(shop, at: start)
        ports.refresh([], at: start + 60)
        #expect(ports.activity[id] == .starting(20, since: start))
        ports.refresh([server(shop.folder)], at: .now)
        #expect(ports.activity.isEmpty)
        #expect(ports.rows.map(\.server?.port) == [3000])
    }

    @Test func itDidntStart() async throws {
        let shop = SavedServer(name: "shop", folder: try project("shop"), command: "nope")
        let id = shop.id.uuidString
        var exit: SavedServer.OnExit?
        let ports = Ports(launch: { exit = $1; return 20 })
        ports.saved = [shop]
        ports.start(shop)
        exit?(20, false)
        while ports.activity[id]?.isBusy == true { await Task.yield() }
        #expect(ports.activity[id] == .didntStart)
        ports.update(shop)
        #expect(ports.activity[id] == .didntStart)
        ports.update(SavedServer(id: shop.id, name: "shop", folder: shop.folder, command: "pnpm dev"))
        #expect(ports.activity.isEmpty)

        // Up for a moment, like a second Next.js in one folder.
        ports.start(shop)
        ports.refresh([server(shop.folder, startedFor: shop.id)], at: .now + 1)
        #expect(ports.activity.isEmpty)
        exit?(20, false)
        while ports.activity.isEmpty { await Task.yield() }
        #expect(ports.activity[id] == .didntStart)

        // Closing the panel clears what went wrong, and leaves one that's starting alone.
        ports.clearFailures()
        #expect(ports.activity.isEmpty)
        ports.start(shop)
        ports.clearFailures()
        #expect(ports.activity[id]?.isBusy == true)

        let gone = SavedServer(name: "gone", folder: "\(root)/gone", command: "pnpm dev")
        let failing = Ports(launch: { _, _ in throw CocoaError(.fileNoSuchFile) })
        failing.saved = [gone]
        failing.start(gone)
        #expect(failing.activity[gone.id.uuidString] == .folderNotFound)
    }

    /// `docker compose up`: Docker holds its containers' ports.
    @Test func aCommandWithoutAPort() async throws {
        let docker = SavedServer(name: "db", folder: try project("shop"), command: "docker compose up")
        let id = docker.id.uuidString
        var exit: SavedServer.OnExit?
        var sent: [Int32] = []
        let ports = Ports(processes: { [Proc(pid: 20, parent: 1, group: 20)] }, signal: { sent.append($1) },
                          launch: { exit = $1; return 20 })
        ports.saved = [docker]
        let up = try #require(Server.servers(from: [listener(pid: 20, port: nil, saved: docker.id, cwd: docker.folder)]).first)
        let start = Date(timeIntervalSince1970: 0)
        ports.start(docker, at: start)
        ports.refresh([up], at: start + 9)
        #expect(ports.activity[id]?.isBusy == true)
        ports.refresh([up], at: start + 11)
        #expect(ports.activity.isEmpty && ports.running == [id])

        // It's stopped once the command ends, which Docker takes its time over.
        ports.stop(try #require(ports.rows.first), at: start + 20)
        ports.refresh([up], at: start + 30)
        #expect(sent == [SIGINT] && ports.activity[id]?.isStopping == true)
        ports.refresh([up], at: start + 31)
        #expect(sent == [SIGINT, SIGTERM])
        ports.refresh([up], at: start + 33)
        #expect(ports.activity[id] == .didntStop && ports.running == [id])
        ports.refresh([], at: start + 34)
        #expect(ports.activity.isEmpty && ports.running.isEmpty)

        // `docker compose up -d` ends by itself.
        ports.start(docker)
        exit?(20, true)
        while ports.activity[id]?.isBusy == true { await Task.yield() }
        #expect(ports.activity[id] == .finished)
    }

    @Test func aRowMovesOnceItsUpOrStopped() throws {
        let shop = SavedServer(name: "shop", folder: try project("shop", git: true), command: "pnpm dev")
        let id = shop.id.uuidString
        let ports = Ports(processes: { [Proc(pid: 1, parent: 0, group: 1), Proc(pid: 20, parent: 0, group: 20)] },
                          signal: { _, _ in }, launch: { _, _ in 20 })
        ports.saved = [shop]
        let up = server(shop.folder)
        let start = Date(timeIntervalSince1970: 0)
        func isRunning(_ servers: [Server], at seconds: TimeInterval) -> Bool {
            ports.refresh(servers, at: start + seconds)
            return ports.running == [id]
        }

        ports.start(shop, at: start)
        #expect(!isRunning([], at: 0.25))
        // Up already, but a double-click's second click may still be coming.
        #expect(!isRunning([up], at: 0.4))
        #expect(isRunning([up], at: 0.75))

        ports.stop(try #require(ports.rows.first), thenStart: true, at: start + 2)
        #expect(isRunning([], at: 2.5))
        #expect(isRunning([], at: 3))
        #expect(ports.activity[id] == .starting(20, since: start + 3))
        #expect(isRunning([up], at: 4))

        ports.stop(try #require(ports.rows.first), at: start + 5)
        #expect(isRunning([], at: 5.5))
        #expect(!isRunning([], at: 6))

        // Stopped before it was up, it was never in Running.
        ports.start(shop, at: start + 7)
        ports.stop(try #require(ports.rows.first), at: start + 8)
        #expect(!isRunning([], at: 8.5))
    }

    @Test func restartIsStopThenStart() throws {
        let shop = SavedServer(name: "shop", folder: try project("shop", git: true), command: "pnpm dev")
        let id = shop.id.uuidString
        let ports = Ports(processes: { [Proc(pid: 1, parent: 0, group: 1), Proc(pid: 20, parent: 0, group: 20)] },
                          signal: { _, _ in }, launch: { _, _ in 20 })
        ports.saved = [shop]
        let start = Date(timeIntervalSince1970: 0)
        ports.refresh([server(shop.folder)], at: start)
        ports.stop(try #require(ports.rows.first), thenStart: true, at: start)
        ports.refresh([], at: start + 0.5)
        #expect(ports.activity[id] == .stopping(ports: [3000], since: start, signal: SIGINT, thenStart: true))
        ports.refresh([], at: start + 1)
        #expect(ports.activity[id] == .starting(20, since: start + 1))
    }

    @Test func stopLeavesAnotherInItsFolderAlone() throws {
        let shop = SavedServer(name: "shop", folder: try project("shop", git: true), command: "pnpm dev")
        var sent: Set<pid_t> = []
        let ports = Ports(processes: { [Proc(pid: 20, parent: 1, group: 20), Proc(pid: 30, parent: 1, group: 30)] },
                          signal: { pid, _ in sent.insert(pid) })
        ports.saved = [shop]
        func running(_ pid: pid_t, port: UInt16) -> Server {
            Server(ports: [port], pids: [pid], main: listener(cwd: shop.folder), saved: nil,
                   project: Server.project(of: shop.folder))
        }
        let start = Date(timeIntervalSince1970: 0)
        ports.refresh([running(20, port: 3000), running(30, port: 3001)], at: start)
        ports.stop(try #require(ports.rows.first { $0.saved == shop }), at: start)
        // The other one is the row's server now.
        ports.refresh([running(30, port: 3001)], at: start + 0.5)
        ports.refresh([running(30, port: 3001)], at: start + 1)
        #expect(sent == [20])
        #expect(ports.activity.isEmpty)
    }

    @Test func stopWhileStarting() throws {
        let shop = SavedServer(name: "shop", folder: try project("shop"), command: "pnpm dev")
        var sent: [String] = []
        let ports = Ports(processes: { [Proc(pid: 20, parent: 5, group: 20), Proc(pid: 21, parent: 20, group: 20)] },
                          signal: { sent.append("\($1) \($0)") }, launch: { _, _ in 20 })
        ports.saved = [shop]
        let start = Date(timeIntervalSince1970: 0)
        ports.start(shop, at: start)
        let row = try #require(ports.rows.first)
        // A double-click's second click, where Stop has just appeared.
        ports.stop(row, at: start + 0.3)
        #expect(sent.isEmpty)
        ports.stop(row, at: start + 2)
        ports.stop(row, at: start + 2.1)
        #expect(sent.sorted() == ["\(SIGINT) 20", "\(SIGINT) 21"])
        ports.refresh([], at: start + 3)
        #expect(ports.activity.isEmpty)
    }

    @Test func theListIsSavedAndAnUnreadableOneIsSetAside() throws {
        let shop = try project("shop", scripts: "dev", "start")
        let file = URL(filePath: "\(root)/data/servers.json")
        let ports = Ports(file: file)
        let first = ports.add([URL(filePath: root)])
        #expect(ports.saved.count == 1)
        // The folder they're all in adds only new ones. The project itself, picked again, is for another command.
        #expect(ports.add([URL(filePath: root)]) == first)
        #expect(ports.saved.count == 1)
        _ = ports.add([URL(filePath: shop)])
        _ = ports.add([URL(filePath: shop)])
        #expect(ports.saved.map(\.name) == ["shop", "shop 2", "shop 3"])
        #expect(ports.saved.map(\.command) == ["npm run dev", "npm run start", ""])
        #expect(Ports(file: file).saved == ports.saved)

        try Data("oops".utf8).write(to: file)
        #expect(Ports(file: file).saved.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: "\(root)/data").first?.contains("unreadable") == true)
    }
}
