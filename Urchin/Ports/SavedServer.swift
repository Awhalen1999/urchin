import Foundation

/// A server the user added: where it works, and the command that starts it.
nonisolated struct SavedServer: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var folder: String
    var command: String

    var folderExists: Bool { FileManager.default.fileExists(atPath: folder) }
    // ponytail: two servers renamed to one name share a log. Add the id if that turns up.
    var log: URL { Self.logs.appending(path: "\(name.replacing("/", with: "-")).log") }
    static let logs = URL.libraryDirectory.appending(path: "Logs/Urchin")

    /// The variable that says which saved server a process was started for.
    static let label = "URCHIN_SERVER"

    /// Its process, and whether it ended without an error.
    typealias OnExit = @Sendable (pid_t, Bool) -> Void

    func launch(onExit: @escaping OnExit) throws -> pid_t {
        try FileManager.default.createDirectory(at: Self.logs, withIntermediateDirectories: true)
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log)
        let process = shell(command, setting: Self.label, to: id.uuidString)
        process.standardInput = try Self.openInput()
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = {
            onExit($0.processIdentifier, $0.terminationReason == .exit && $0.terminationStatus == 0)
        }
        try process.run()
        return process.processIdentifier
    }

    /// In its folder, through the user's own shell and its setup, so it finds what Terminal finds.
    private func shell(_ command: String, setting variable: String, to value: String) -> Process {
        let environment = ProcessInfo.processInfo.environment
        let process = Process()
        process.executableURL = URL(filePath: environment["SHELL"] ?? "/bin/zsh")
        process.arguments = ["-ilc", command]
        process.currentDirectoryURL = URL(filePath: folder)
        process.environment = environment.merging([variable: value]) { $1 }
        return process
    }

    /// Why it can't start, as far as anyone can tell without starting it. When in doubt it says nothing.
    func problem() async -> String? {
        guard folderExists else { return "Folder not found" }
        let words = command.split(separator: " ").map(String.init)
        guard let program = words.first, program.allSatisfy({ $0.isLetter || $0.isNumber || "._-+/".contains($0) }) else { return nil }
        guard await finds(program) else { return "Command not found: \(program)" }
        // pnpm, yarn and bun run an installed program by the same name too.
        guard let script = script(in: words), !Self.scripts(in: package).contains(script),
              !FileManager.default.fileExists(atPath: "\(package)/node_modules/.bin/\(script)") else { return nil }
        return "Script not found: \(script)"
    }

    /// "dev" in "npm run dev" and "pnpm dev". With an option it may be another folder's.
    private func script(in words: [String]) -> String? {
        guard Self.packageManagers.contains(words[0]) else { return nil }
        if words.count == 3, words[1] == "run", !words[2].contains(".") { return words[2] }
        // npm has a `start` of its own.
        return words.count == 2 && words[0] != "npm" && Self.kinds.contains(words[1]) ? words[1] : nil
    }

    /// The nearest folder, going up, with a package.json: where npm looks.
    private var package: String {
        sequence(first: folder) { $0 == "/" ? nil : ($0 as NSString).deletingLastPathComponent }
            .first { FileManager.default.fileExists(atPath: "\($0)/package.json") } ?? folder
    }

    /// The program goes in as a variable, so the shell only ever looks for what's typed, and never runs it.
    private func finds(_ program: String) async -> Bool {
        await withCheckedContinuation { found in
            let process = shell("command -v \"$URCHIN_PROGRAM\"", setting: "URCHIN_PROGRAM", to: program)
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { found.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch { found.resume(returning: true) }
        }
    }

    /// An input that never closes, even when Urchin quits: watchers like esbuild end when theirs does.
    private static func openInput() throws -> FileHandle {
        let pipe = URL.temporaryDirectory.appending(path: UUID().uuidString)
        mkfifo(pipe.path, 0o600)
        defer { unlink(pipe.path) }
        return try FileHandle(forUpdating: pipe)
    }
}

nonisolated extension SavedServer {
    /// Named "shop", or "shop worker" for a folder inside it.
    init(folder: String) {
        let project = Server.project(of: folder).lastPathComponent
        let own = URL(filePath: folder).lastPathComponent
        self.init(name: own == project ? own : "\(project) \(own)", folder: folder,
                  command: Self.commands(in: folder).first ?? "")
    }

    /// Every project with a `dev` script, up to two folders down, or else the folder itself.
    static func found(in folder: String) -> [SavedServer] {
        let projects = projects(in: folder, depth: 2)
        return (projects.isEmpty ? [folder] : projects).map(SavedServer.init(folder:))
    }

    static let packageManagers = ["npm", "pnpm", "yarn", "bun"]

    /// The scripts that start something, likeliest first.
    private static let kinds = ["dev", "start", "serve", "preview", "storybook"]

    /// What it would likely run: those scripts, "dev:web" with "dev", and Docker, which often runs beside
    /// the first.
    static func commands(in folder: String) -> [String] {
        let scripts = scripts(in: folder).sorted()
        var commands = kinds.flatMap { kind in
            scripts.filter { $0 == kind || $0.hasPrefix("\(kind):") }
        }.map { command($0, in: folder) }
        if ["compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml"]
            .contains(where: { FileManager.default.fileExists(atPath: "\(folder)/\($0)") }) {
            commands.insert("docker compose up", at: min(1, commands.count))
        }
        return commands
    }

    static func command(_ script: String, in folder: String) -> String {
        "\(runner(in: folder) ?? runner(in: Server.project(of: folder).path) ?? "npm run") \(script)"
    }

    static func scripts(in folder: String) -> Set<String> {
        struct Package: Decodable { let scripts: [String: String] }
        guard let data = FileManager.default.contents(atPath: folder + "/package.json"),
              let package = try? JSONDecoder().decode(Package.self, from: data) else { return [] }
        return Set(package.scripts.keys)
    }

    private static func runner(in folder: String) -> String? {
        [("pnpm-lock.yaml", "pnpm"), ("yarn.lock", "yarn"), ("bun.lock", "bun run"), ("bun.lockb", "bun run"),
         ("package-lock.json", "npm run")]
            .first { FileManager.default.fileExists(atPath: "\(folder)/\($0.0)") }?.1
    }

    /// Below a lockfile, a package without its own is part of that project.
    private static func projects(in folder: String, depth: Int) -> [String] {
        let own = scripts(in: folder).contains("dev") ? [folder] : []
        guard depth > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return own }
        let isLocked = runner(in: folder) != nil
        return own + names.filter { !$0.hasPrefix(".") && $0 != "node_modules" }
            .flatMap { projects(in: "\(folder)/\($0)", depth: depth - 1) }
            .filter { !isLocked || runner(in: $0) != nil }
    }
}
