import Foundation
import Testing
@testable import Platform

struct ProcessSignalTests {
    private func start(_ script: String) throws -> Process {
        let process = Process()
        let ready = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        process.standardOutput = ready
        try process.run()
        _ = ready.fileHandleForReading.readData(ofLength: 1)
        return process
    }

    @Test func onlyAProcessThatHandlesTheSignalGetsIt() throws {
        let plain = try start("echo; sleep 5; exit 0"), traps = try start("trap : USR2; echo; sleep 5; exit 0")
        defer { plain.terminate(); traps.terminate() }
        #expect(!ProcessSignal.handles(SIGUSR2, pid: plain.processIdentifier))
        #expect(ProcessSignal.handles(SIGUSR2, pid: traps.processIdentifier))
        #expect(!ProcessSignal.handles(SIGUSR1, pid: traps.processIdentifier))
    }
}
