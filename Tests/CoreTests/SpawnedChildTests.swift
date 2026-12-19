import Foundation
import Testing
@testable import Core

@Suite("Spawned child", .tags(.subprocess))
struct SpawnedChildTests {
    @Test("A background process left by a child that exits at once is killed with its group")
    func killsTheGroupOfAChildThatAlreadyExited() async throws {
        let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent("ud-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }
        await #expect(throws: ShellFailure.self) {
            try await Shell.run(
                "/bin/sh", ["-c", "sleep 30 & echo $! > \"$1\"; exit 0", "sh", pidFile.path],
                timeout: .seconds(1)
            )
        }
        let recorded = try String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let grandchild = try #require(pid_t(recorded))
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while kill(grandchild, 0) == 0 && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(kill(grandchild, 0) != 0)
    }

    @Test("A child that exited keeps its pid until it is reaped, so its group cannot be reused")
    func keepsThePidUntilReaped() throws {
        let null = open("/dev/null", O_RDWR)
        try #require(null >= 0)
        defer { close(null) }
        var child = try SpawnedChild.launch(
            executable: "/bin/sh", arguments: ["-c", "exit 3"], environment: [:], cwd: nil,
            qualityOfService: .default, standardInput: null, standardOutput: null, standardError: null
        )
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while child.stillRunning() && ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.01) }
        #expect(!child.stillRunning())
        #expect(kill(child.pid, 0) == 0)
        child.waitUntilExit()
        #expect(child.terminationStatus == 3)
        #expect(kill(child.pid, 0) != 0)
    }

    @Test("A child killed by a signal reports the signal's number")
    func reportsTheSignal() async throws {
        let result = try await Shell.run("/bin/sh", ["-c", "kill -9 $$"])
        #expect(result.status == SIGKILL)
    }

    @Test("A descriptor the app holds open is not inherited")
    func inheritsOnlyTheStandardDescriptors() async throws {
        let descriptor = open("/dev/null", O_RDONLY)
        try #require(descriptor > STDERR_FILENO)
        defer { close(descriptor) }
        let result = try await Shell.run(
            "/bin/sh", ["-c", "[ -e /dev/fd/\(descriptor) ] && echo inherited || echo closed"]
        )
        #expect(result.trimmed == "closed")
    }

    @Test("Each quality of service maps to its class and the default asks for none")
    func mapsQualityOfService() {
        #expect(SpawnedChild.qosClass(.userInteractive) == QOS_CLASS_USER_INTERACTIVE)
        #expect(SpawnedChild.qosClass(.userInitiated) == QOS_CLASS_USER_INITIATED)
        #expect(SpawnedChild.qosClass(.utility) == QOS_CLASS_UTILITY)
        #expect(SpawnedChild.qosClass(.background) == QOS_CLASS_BACKGROUND)
        #expect(SpawnedChild.qosClass(.default) == nil)
    }
}
