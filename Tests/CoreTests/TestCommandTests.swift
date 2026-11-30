import Foundation
import Testing
@testable import Core

@Suite("TestCommand")
struct TestCommandTests {
    @Test("recognises the test runners agents reach for", arguments: [
        "./Tools/test-core.sh DiffParser",
        "make test",
        "make test-browser",
        "swift test --filter Store",
        "php artisan test --filter=Billing",
        "vendor/bin/pest",
        "pest --parallel",
        "bun test",
        "bun run test:unit",
        "npm test",
        "npm run test",
        "pnpm test",
        "yarn test",
        "pytest -q tests/",
        "python3 -m pytest",
        "go test ./...",
        "cargo test --workspace",
        "cargo nextest run",
        "npx vitest run",
        "UD_TEST_ID=7 ./Tools/test-core.sh Store",
        "cd Packages/core && swift test",
        "bash -lc 'go test ./...'",
        "/bin/zsh -lc \"cargo test\"",
        "timeout 600 swift test",
        "xcodebuild -scheme App test",
    ])
    func recognises(_ command: String) {
        #expect(TestCommand.recognise(command) != nil)
    }

    @Test("leaves commands that only mention a test alone", arguments: [
        "git commit -m \"test: cover the parser\"",
        "grep -rn test Sources",
        "cat Tests/CoreTests/StoreTests.swift",
        "swift build",
        "make lint",
        "npm install",
        "gh pr view --json title",
        "echo make test",
        "ls tests",
    ])
    func ignores(_ command: String) {
        #expect(TestCommand.recognise(command) == nil)
    }

    @Test("a bare run makes its own exit the test's verdict both ways")
    func bareRun() throws {
        let test = try #require(TestCommand.recognise("./Tools/test-core.sh Store"))
        #expect(test.successMeansPassed)
        #expect(test.failureMeansFailed)
    }

    @Test("a pipe into tail hides the tests' exit")
    func pipeHidesExit() throws {
        let test = try #require(TestCommand.recognise("./Tools/test-core.sh Store 2>&1 | tail -40"))
        #expect(!test.successMeansPassed)
        #expect(!test.failureMeansFailed)
    }

    @Test("pipefail keeps the tests' exit through a pipe")
    func pipefailKeepsExit() throws {
        let test = try #require(TestCommand.recognise("set -o pipefail; swift test 2>&1 | tail -40"))
        #expect(test.successMeansPassed)
        #expect(test.failureMeansFailed)
    }

    @Test("a later command chained with && keeps a success but not a failure")
    func laterAnd() throws {
        let test = try #require(TestCommand.recognise("swift test && git push"))
        #expect(test.successMeansPassed)
        #expect(!test.failureMeansFailed)
    }

    @Test("a build before the tests leaves a failure unattributed")
    func buildBefore() throws {
        let test = try #require(TestCommand.recognise("swift build && swift test"))
        #expect(test.successMeansPassed)
        #expect(!test.failureMeansFailed)
    }

    @Test("|| true, a later ; and a background run all hide the verdict", arguments: [
        "swift test || true",
        "swift test; echo done",
        "swift test &",
    ])
    func hidden(_ command: String) throws {
        let test = try #require(TestCommand.recognise(command))
        #expect(!test.successMeansPassed)
        #expect(!test.failureMeansFailed)
    }

    @Test("a wrapped script keeps the command as the agent wrote it")
    func wrappedKeepsOuterCommand() throws {
        let test = try #require(TestCommand.recognise("bash -lc 'swift test | tail'"))
        #expect(test.command == "bash -lc 'swift test | tail'")
        #expect(!test.successMeansPassed)
    }
}
