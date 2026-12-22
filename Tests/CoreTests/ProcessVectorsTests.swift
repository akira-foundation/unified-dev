import Foundation
import Testing
@testable import Core

@Suite("Reading the arguments and environment of processes")
struct ProcessVectorsTests {
    @Test func theEnvironmentOfThisProcessIsAmongWhatIsRead() throws {
        let vectors = try #require(ProcessVectors.ofThisUser())
        let own = try #require(vectors.first { $0.pid == ProcessInfo.processInfo.processIdentifier })
        let readsEnvironment = own.strings?.contains { $0.hasPrefix("PATH=") } == true

        #expect(readsEnvironment)
    }

    @Test func thisProcessIsNotAmongTheOthers() throws {
        let others = try #require(ProcessVectors.ofOtherProcesses())
        let includesItself = others.contains { $0.pid == ProcessInfo.processInfo.processIdentifier }

        #expect(!includesItself)
    }

    @Test func aDescriptionNeverCarriesWhatTheProcessHolds() {
        let vector = ProcessVector(pid: 7, strings: ["TOKEN=secret-value"])

        #expect(!String(describing: vector).contains("secret-value"))
        #expect(!String(reflecting: vector).contains("secret-value"))
        #expect(!String(describing: [vector]).contains("secret-value"))
    }

    @Test func aMirrorNeverReachesWhatTheProcessHolds() {
        let vector = ProcessVector(pid: 7, strings: ["TOKEN=secret-value"])
        var dumped = ""

        dump(vector, to: &dumped)

        #expect(!dumped.contains("secret-value"))
        #expect(Mirror(reflecting: vector).children.map(\.label) == ["pid"])
    }

    @Test func aRunningProcessIsNotEndingAndAReapedOneCountsAsGone() async throws {
        let sleeper = try ChildProcess("/bin/sleep", ["30"])
        let whileRunning = ProcessVectors.isEnding(pid: sleeper.process.processIdentifier)
        await sleeper.stop()

        #expect(!whileRunning)
        #expect(ProcessVectors.isEnding(pid: sleeper.process.processIdentifier))
    }

    @Test func aChildNobodyHasWaitedForIsEnding() async throws {
        var spawned: pid_t = 0
        let path = strdup("/usr/bin/true")
        defer { free(path) }
        let environment: [UnsafeMutablePointer<CChar>?] = [nil]
        let status = posix_spawn(&spawned, "/usr/bin/true", nil, nil, [path, nil], environment)
        try #require(status == 0)
        let child = spawned
        defer { waitpid(child, nil, 0) }

        var attempts = 0
        while !ProcessVectors.isEnding(pid: child), attempts < 1_000 {
            attempts += 1
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(ProcessVectors.isEnding(pid: child))
    }

    @Test func onlyTheUnreadableAreReadAgainAndOnlyWhileAnyRemain() {
        var calls: [Int32: Int] = [:]
        var pauses = 0
        let vectors = ProcessVectors.settle(
            pids: [1, 2],
            rereads: 10,
            read: { pid in
                calls[pid, default: 0] += 1
                return pid == 1 || calls[pid, default: 0] > 1 ? .strings(["x"]) : .unreadable
            },
            isEnding: { _ in false },
            pause: { pauses += 1 }
        )

        #expect(vectors.map(\.pid) == [1, 2])
        #expect(calls == [1: 1, 2: 2])
        #expect(pauses == 1)
    }

    @Test func aProcessThatBecomesReadableOnARereadIsRead() {
        var reads = 0
        let vectors = ProcessVectors.settle(
            pids: [7],
            read: { _ in
                reads += 1
                return reads < 3 ? .unreadable : .strings(["sleep"])
            },
            isEnding: { _ in false },
            pause: {}
        )

        #expect(vectors == [ProcessVector(pid: 7, strings: ["sleep"])])
    }

    @Test func aProcessThatNeverBecomesReadableIsReportedUnreadable() {
        let vectors = ProcessVectors.settle(
            pids: [7], rereads: 3, read: { _ in .unreadable }, isEnding: { _ in false }, pause: {}
        )

        #expect(vectors == [ProcessVector(pid: 7, strings: nil)])
    }

    @Test func aProcessThatExitsOrDiesWhileBeingReadIsDropped() {
        let gone = ProcessVectors.settle(pids: [7], read: { _ in .gone }, isEnding: { _ in false }, pause: {})
        let zombie = ProcessVectors.settle(pids: [7], read: { _ in .unreadable }, isEnding: { _ in true }, pause: {})

        #expect(gone.isEmpty)
        #expect(zombie.isEmpty)
    }

    @Test func aProcessStillTearingDownCountsAsEndingThoughItIsNotYetAZombie() {
        #expect(ProcessVectors.isEnding(status: Int8(SRUN), flags: P_WEXIT | P_LP64))
        #expect(ProcessVectors.isEnding(status: Int8(SZOMB), flags: P_LP64))
        #expect(!ProcessVectors.isEnding(status: Int8(SRUN), flags: P_LP64 | P_EXEC))
        #expect(!ProcessVectors.isEnding(status: Int8(SSLEEP), flags: 0))
    }

    @Test func aTableThatGrewBetweenMeasuringAndReadingIsReadAgain() {
        var reads = 0
        let rows = ProcessVectors.readTable(attempts: 5) { () -> ProcessVectors.TableRead<Int> in
            reads += 1
            return reads < 3 ? .grew : .rows([1, 2])
        }

        #expect(rows == [1, 2])
        #expect(reads == 3)
    }

    @Test func aTableThatKeepsGrowingGivesUpAfterItsAttempts() {
        var reads = 0
        let rows = ProcessVectors.readTable(attempts: 4) { () -> ProcessVectors.TableRead<Int> in
            reads += 1
            return .grew
        }

        #expect(rows == nil)
        #expect(reads == 4)
    }

    @Test func aTableThatCannotBeReadIsNotAskedAgain() {
        var reads = 0
        let rows = ProcessVectors.readTable(attempts: 4) { () -> ProcessVectors.TableRead<Int> in
            reads += 1
            return .failed
        }

        #expect(rows == nil)
        #expect(reads == 1)
    }

    @Test func theArgumentCountAndEveryStringAreRead() {
        var bytes: [UInt8] = [2, 0, 0, 0]
        bytes += Array("/bin/sleep".utf8) + [0, 0, 0]
        bytes += Array("sleep".utf8) + [0]
        bytes += Array("120".utf8) + [0]
        bytes += Array("A=1".utf8) + [0, 0]

        #expect(ProcessVectors.strings(inArguments: bytes[...]) == ["/bin/sleep", "sleep", "120", "A=1"])
    }
}
