import Foundation

/// A server the user added: where it works, and the command that starts it.
nonisolated struct SavedServer: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var folder: String
    var command: String

    var folderExists: Bool { FileManager.default.fileExists(atPath: folder) }
    // ponytail: two servers with one name share a log. Add the id if that turns up.
    var log: URL {
        .libraryDirectory.appending(path: "Logs/Urchin/\(name.replacing("/", with: "-")).log")
    }

    /// The variable that says which saved server a process was started for.
    static let label = "URCHIN_SERVER"

    /// Through the user's own shell and its setup, so it finds what Terminal finds.
    func launch(onExit: @escaping @Sendable (pid_t) -> Void) throws -> pid_t {
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log)
        let environment = ProcessInfo.processInfo.environment

        let process = Process()
        process.executableURL = URL(filePath: environment["SHELL"] ?? "/bin/zsh")
        process.arguments = ["-ilc", command]
        process.currentDirectoryURL = URL(filePath: folder)
        process.environment = environment.merging([Self.label: id.uuidString]) { $1 }
        process.standardInput = try Self.openInput()
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { onExit($0.processIdentifier) }
        try process.run()
        return process.processIdentifier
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

    /// Likeliest first.
    static func commands(in folder: String) -> [String] {
        let scripts = scripts(in: folder)
        return ["dev", "start", "serve", "preview"].filter(scripts.contains).map { command($0, in: folder) }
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
