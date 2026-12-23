import Darwin
import Foundation
import Testing
@testable import Urchin

/// The scan against a real listener: one the test opens on loopback and closes itself.
struct ScanTests {
    @Test func itSeesAListenerAndItsProcess() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        try #require(fd >= 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, length) == 0 && listen(fd, 1) == 0 && getsockname(fd, $0, &length) == 0
            }
        }
        try #require(bound)
        let port = UInt16(bigEndian: address.sin_port)

        let mine = Scan.listeners().filter { $0.pid == getpid() }
        #expect(mine.map(\.port) == [port])
        #expect(mine.first?.name == "Urchin")
        #expect(mine.first?.cwd == FileManager.default.currentDirectoryPath)
        #expect(mine.first.map { $0.start <= .now && $0.start > .now - 600 } == true)
        let me = Scan.processes().first { $0.pid == getpid() }
        #expect(me == Proc(pid: getpid(), parent: getppid(), group: getpgrp()))
        #expect(Scan.arguments(getpid()) == CommandLine.arguments)

        close(fd)
        #expect(!Scan.listeners().contains { $0.pid == getpid() })
    }
}
