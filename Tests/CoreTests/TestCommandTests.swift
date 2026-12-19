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
        "./run-tests.sh",
        "env -u CI swift test",
        "nice -n 10 go test ./...",
        "timeout -k 5 60 cargo test",
        "npx -p jest jest",
        "uv run --with pytest pytest",
        "pnpm --filter web test",
        "npm --prefix app test",
        "echo hi # don't\nswift test",
        "./gradlew build test",
        "./mvnw clean test",
        "gradle check",
        "sudo swift test",
        "make -C app test",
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
        "./deploy-latest.sh",
        "./setup-test-db.sh",
        "cargo test --no-run",
        "swift test list",
        "pytest --collect-only",
        "jest --listTests",
        "swift test --help",
        "pytest -h",
        "./gradlew build -x test",
        "mvn test -DskipTests",
        "mvn test -Dmaven.test.skip=true",
        "cat <<< 'swift test'",
        "command -v pytest",
        "command -V jest",
        "just --show test",
        "tox -a",
        "tox --listenvs",
        "make -q test",
        "make --recon test",
        "ctest --show-only",
        "make -f test.mk build",
        "pytest -x --collect-only",
        "pnpm -w test --help",
        "bash -lc \"echo $(cd app; pytest -q)\"",
        "echo $(swift test)",
        "echo `swift test`",
        "zsh -lc 'echo $(cargo test)'",
        "make -n test",
        "just --dry-run test",
        "./gradlew check -x test",
        "./gradlew test -m",
        "go test -c ./...",
        "go test -n ./...",
        "tox -l",
        "ctest -N",
        "make -C test build",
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

    @Test("set +o pipefail and a mere mention leave a pipe's exit hidden", arguments: [
        "set -o pipefail; set +o pipefail; swift test | tail",
        "echo pipefail; swift test | tail",
    ])
    func pipefailOff(_ command: String) throws {
        #expect(try #require(TestCommand.recognise(command)).successMeansPassed == false)
    }

    @Test("with pipefail a pipe keeps a pass, but a failure may be the reader's")
    func pipefailFailureIsNotTheTests() throws {
        let test = try #require(TestCommand.recognise("set -o pipefail; swift test 2>&1 | grep FAIL"))
        #expect(test.successMeansPassed)
        #expect(!test.failureMeansFailed)
    }

    @Test("every test in the line must have its own exit seen", arguments: [
        "swift test --filter A; swift test --filter B",
        "swift test || swift test",
        "make test-db || pytest",
        "swift build || swift test",
        "false && set -o pipefail; swift test | tail",
        "trap 'exit 0' EXIT; swift test",
        "swift test; exit 0",
    ])
    func everyTestCounts(_ command: String) throws {
        #expect(try #require(TestCommand.recognise(command)).successMeansPassed == false)
    }

    @Test("anything that can fail before the tests leaves a failure unattributed", arguments: [
        "cd missing && swift test",
        "source .venv/bin/activate && pytest",
        "set -euo pipefail\nnpm ci\nnpm test",
    ])
    func setupCanFail(_ command: String) throws {
        let test = try #require(TestCommand.recognise(command))
        #expect(!test.failureMeansFailed)
    }

    @Test("an export or a plain sequence before the tests leaves their failure theirs", arguments: [
        "export CI=1 && swift test",
        "echo start; swift test",
    ])
    func harmlessBefore(_ command: String) throws {
        #expect(try #require(TestCommand.recognise(command)).failureMeansFailed)
    }

    @Test("a newline is a sequence, so a later line hides the exit")
    func newlineSequence() throws {
        #expect(try #require(TestCommand.recognise("swift test\necho done")).successMeansPassed == false)
    }

    @Test("&> redirects rather than backgrounds")
    func redirectAll() throws {
        #expect(try #require(TestCommand.recognise("swift test &> log")).successMeansPassed)
    }

    @Test("a heredoc body and a comment are not commands", arguments: [
        "cat > notes.txt <<'EOF'\nswift test\nEOF\necho saved",
        "echo hi # don't run swift test",
    ])
    func heredocAndComment(_ command: String) {
        #expect(TestCommand.recognise(command) == nil)
    }

    @Test("a test after a heredoc or a here-string is still read")
    func afterHeredoc() throws {
        let heredoc = try #require(TestCommand.recognise("cat > a.txt <<EOF\nx\nEOF\nswift test"))
        #expect(heredoc.successMeansPassed)
        let hereString = try #require(TestCommand.recognise("cat <<< x && swift test"))
        #expect(hereString.successMeansPassed)
    }

    @Test("a wrapped script sent to the background is not unwrapped, so it is not a test run")
    func backgroundedWrapper() {
        #expect(TestCommand.recognise("bash -c 'swift test' &") == nil)
    }

    @Test("a reader piped into the tests under pipefail, or an assignment that runs a command, can fail first",
          arguments: [
              "set -o pipefail; cat cases.txt | swift test",
              "ROOT=\"$(git rev-parse --show-toplevel)\" && swift test",
              "ROOT=`pwd` && swift test",
          ])
    func setupThatCanFail(_ command: String) throws {
        let test = try #require(TestCommand.recognise(command))
        #expect(!test.failureMeansFailed)
    }

    @Test("a plain assignment, or a reader piped in without pipefail, leaves a failure the tests'", arguments: [
        "ROOT=. && swift test",
        "cat cases.txt | swift test",
    ])
    func setupThatCannotFail(_ command: String) throws {
        #expect(try #require(TestCommand.recognise(command)).failureMeansFailed)
    }
}
