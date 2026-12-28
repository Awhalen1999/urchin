import AppKit
import UniformTypeIdentifiers

/// Where Show Log opens a log: Console, or a terminal the user picked, which follows it as it's written.
enum LogApp {
    private static let key = "logTerminal"

    /// Nil is Console. So is a terminal that's no longer on this Mac.
    static var terminal: URL? {
        get { UserDefaults.standard.string(forKey: key).flatMap(find) }
        set { UserDefaults.standard.set(newValue.flatMap(id), forKey: key) }
    }

    /// The apps that say they run programs. By id, because macOS lists every copy of an app.
    static var terminals: [URL] {
        Set(NSWorkspace.shared.urlsForApplications(toOpen: .unixExecutable).compactMap(id))
            .compactMap(find)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func open(_ log: URL) {
        guard let terminal, let script = try? script(following: log) else {
            NSWorkspace.shared.open(log)
            return
        }
        NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Terminals open a `.command` file by running it. It's beside the log and named like it, so it finds the
    /// log by its own name, and titles the window with it: most would show the whole path.
    static func script(following log: URL) throws -> URL {
        let script = log.deletingPathExtension().appendingPathExtension("command")
        try Data(#"""
            #!/bin/sh
            clear
            printf '\033]0;%s\007' "$(basename "$0" .command)"
            exec tail -n +1 -F "${0%.command}.log"

            """#.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return script
    }

    private static func id(_ app: URL) -> String? {
        Bundle(url: app)?.bundleIdentifier
    }

    private static func find(_ id: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }
}
