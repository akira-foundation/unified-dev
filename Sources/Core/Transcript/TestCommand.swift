import Foundation

public struct TestCommand: Sendable, Equatable {
    public let command: String
    public let successMeansPassed: Bool
    public let failureMeansFailed: Bool

    public static func recognise(_ command: String) -> TestCommand? {
        let line = ShellCommandLine(command)
        if let inner = line.innerScript { return recognise(inner).map { $0.named(command) } }

        let segments = line.segments
        let testIndices = segments.indices.filter { isTest(ShellCommandLine.program(segments[$0].words)) }
        guard let first = testIndices.first else { return nil }

        let preceding = segments[..<first]
        let successMeansPassed = testIndices.allSatisfy(line.exitDecides(forSegmentAt:))
        let errexit = line.errexit(before: first)
        let pipefail = line.pipefail(before: first)
        let nothingBeforeCanStopIt = preceding.allSatisfy { segment in
            isHarmless(segment.words)
                || (segment.following != .and && !(segment.following == .pipe && pipefail) && !errexit)
        }

        return TestCommand(
            command: command,
            successMeansPassed: successMeansPassed,
            failureMeansFailed: successMeansPassed && testIndices.count == 1 && segments[first].following == nil
                && nothingBeforeCanStopIt
        )
    }

    private func named(_ outer: String) -> TestCommand {
        TestCommand(command: outer, successMeansPassed: successMeansPassed, failureMeansFailed: failureMeansFailed)
    }

    private static let harmless: Set<String> = ["export", "set", "unset"]

    private static func isHarmless(_ words: [String]) -> Bool {
        guard let first = words.first else { return true }
        if harmless.contains(first) { return true }
        return words.allSatisfy { OrchestratorShellJudge.isAssignment($0) && !$0.contains("$(") && !$0.contains("`") }
    }

    private static let bareRunners: Set<String> = [
        "pytest", "py.test", "pest", "phpunit", "rspec", "jest", "vitest", "tox", "nox", "ctest", "mocha", "ava",
    ]
    private static let subcommandRunners: Set<String> = [
        "swift", "go", "cargo", "bun", "deno", "dotnet", "mix", "flutter", "dart", "gradle", "gradlew", "mvn",
        "mvnw", "npm", "yarn", "pnpm", "composer", "playwright", "xcodebuild", "zig", "stack", "cabal", "lein",
    ]

    static func isTest(_ words: [String]) -> Bool {
        guard let head = words.first else { return false }
        let name = (head as NSString).lastPathComponent
        let arguments = Array(words.dropFirst())

        guard !runsNoTests(name: name, arguments) else { return false }
        if bareRunners.contains(name) { return true }
        if name.hasSuffix(".sh") { return isTestScript(name) }
        if name.hasPrefix("python"), arguments.first == "-m",
           ["pytest", "unittest"].contains(arguments.dropFirst().first ?? "") { return true }
        if name == "php", arguments.first == "artisan", arguments.dropFirst().first == "test" { return true }
        if makers.contains(name) {
            return positional(arguments).contains { $0 == "test" || $0.hasPrefix("test-") || $0.hasSuffix("-test") }
        }
        if subcommandRunners.contains(head) || subcommandRunners.contains(name) {
            return isTestSubcommand(name: name, arguments)
        }
        return false
    }

    private static let makers: Set<String> = ["make", "gmake", "just"]

    private static let noRunArguments: Set<String> = [
        "--no-run", "--collect-only", "--co", "--listTests", "--list-tests", "--list", "-list", "list",
        "--dry-run", "--help", "-h", "help", "--version",
    ]

    private static let noRunArgumentsByRunner: [String: Set<String>] = [
        "make": ["-n", "--just-print", "--recon", "-q", "--question"],
        "gmake": ["-n", "--just-print", "--recon", "-q", "--question"],
        "just": ["-n", "--show", "--summary"],
        "go": ["-c", "-n"],
        "gradle": ["-m"],
        "gradlew": ["-m"],
        "tox": ["-l", "-a", "--listenvs"],
        "ctest": ["-N", "--show-only"],
    ]

    private static func runsNoTests(name: String, _ arguments: [String]) -> Bool {
        let excludesTests = zip(arguments, arguments.dropFirst())
            .contains { ["-x", "--exclude-task"].contains($0) && $1 == "test" }
        let byRunner = noRunArgumentsByRunner[name] ?? []
        return excludesTests || significant(arguments).contains { runsNoTests($0) || byRunner.contains($0) }
    }

    private static func significant(_ arguments: [String]) -> [String] {
        var rest = ArraySlice(arguments)
        var found: [String] = []
        while let word = rest.first {
            let takesValue = runnerFlagsWithValues.contains(word)
            if !takesValue { found.append(word) }
            rest = rest.dropFirst(takesValue ? 2 : 1)
        }
        return found
    }

    private static func runsNoTests(_ argument: String) -> Bool {
        noRunArguments.contains(argument) || argument.hasPrefix("-DskipTests") || argument.contains("maven.test.skip")
    }

    private static func isTestScript(_ name: String) -> Bool {
        let words = name.dropLast(3).lowercased().split { "-_.".contains($0) }
        let marks: Set<Substring> = ["test", "tests"]
        return words.first.map(marks.contains) == true || words.last.map(marks.contains) == true
    }

    private static let runnerFlagsWithValues: Set<String> = [
        "--filter", "-F", "--prefix", "-C", "--dir", "--cwd", "-w", "--workspace", "--package-path",
        "-scheme", "-project", "-workspace", "-destination", "-configuration", "-p", "--manifest-path",
        "-x", "--exclude-task", "-f", "--file", "--directory", "-run", "-bench", "-skip", "-I",
    ]

    private static func positional(_ arguments: [String]) -> [String] {
        significant(arguments).filter { !$0.hasPrefix("-") }
    }

    private static func isTestSubcommand(name: String, _ arguments: [String]) -> Bool {
        let positional = positional(arguments)
        guard let verb = positional.first else { return false }
        switch name {
        case "npm", "yarn", "pnpm", "bun", "composer":
            if verb == "test" || verb == "t" { return true }
            let script = verb == "run" ? positional.dropFirst().first : (name == "npm" ? nil : verb)
            return script.map { $0 == "test" || $0.hasPrefix("test:") || $0.hasPrefix("test-") } ?? false
        case "cargo":
            return verb == "test" || verb == "nextest"
        case "xcodebuild":
            return positional.contains("test") || positional.contains("test-without-building")
        case "gradle", "gradlew", "mvn", "mvnw":
            return positional.contains("test") || positional.contains("check")
        default:
            return verb == "test"
        }
    }
}
