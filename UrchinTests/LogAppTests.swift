import Foundation
import Testing
@testable import Urchin

struct LogAppTests {
    @Test(.timeLimit(.minutes(1))) func aTerminalFollowsTheLogWhateverItsName() throws {
        let log = FileManager.default.temporaryDirectory.appending(path: "it's \"my\" $HOME `shop` \(UUID().uuidString).log")
        try Data("one\n".utf8).write(to: log)
        let script = try LogApp.script(following: log)
        let terminal = Process()
        let screen = Pipe()
        terminal.executableURL = script
        terminal.standardOutput = screen
        terminal.standardError = FileHandle.nullDevice
        try terminal.run()
        defer {
            terminal.terminate()
            try? FileManager.default.removeItem(at: log)
            try? FileManager.default.removeItem(at: script)
        }

        func waitFor(_ line: String) -> Bool {
            var shown = Data()
            while !String(decoding: shown, as: UTF8.self).contains(line) {
                let more = screen.fileHandleForReading.availableData
                guard !more.isEmpty else { return false }
                shown += more
            }
            return true
        }
        #expect(waitFor("one"))
        let file = try FileHandle(forWritingTo: log)
        try file.seekToEnd()
        try file.write(contentsOf: Data("two\n".utf8))
        #expect(waitFor("two"))
        // A restart empties the log and writes it again.
        try Data("new\n".utf8).write(to: log)
        #expect(waitFor("new"))
    }
}
