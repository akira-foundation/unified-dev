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
        guard let first = testIndices.first, let last = testIndices.last else { return nil }

        let after = segments[last...].compactMap(\.following)
        let pipedThrough: (ShellCommandLine.Operator?) -> Bool = { $0 == .pipe && line.setsPipefail }
        let precedingAreSetup = segments[..<first].allSatisfy { segment in
            segment.following == .sequence || (segment.following == .and && isSetup(segment.words))
        }
        let successMeansPassed = after.allSatisfy { $0 == .and || pipedThrough($0) }

        return TestCommand(
            command: command,
            successMeansPassed: successMeansPassed,
            failureMeansFailed: successMeansPassed && after.allSatisfy(pipedThrough) && precedingAreSetup
                && testIndices.count == 1
        )
    }

    private func named(_ outer: String) -> TestCommand {
        TestCommand(command: outer, successMeansPassed: successMeansPassed, failureMeansFailed: failureMeansFailed)
    }

    private static let setup: Set<String> = ["cd", "export", "source", ".", "set", "pushd", "unset"]

    private static func isSetup(_ words: [String]) -> Bool {
        guard let first = words.first else { return true }
        return setup.contains(first) || words.allSatisfy(ShellCommandLine.isAssignment)
    }

    private static let bareRunners: Set<String> = [
        "pytest", "py.test", "pest", "phpunit", "rspec", "jest", "vitest", "tox", "nox", "ctest", "mocha", "ava",
    ]
    private static let subcommandRunners: Set<String> = [
        "swift", "go", "cargo", "bun", "deno", "dotnet", "mix", "flutter", "dart", "gradle", "./gradlew", "mvn",
        "./mvnw", "npm", "yarn", "pnpm", "composer", "playwright", "xcodebuild", "zig", "stack", "cabal", "lein",
    ]
    private static let testVerbs: Set<String> = ["test", "t", "nextest", "check"]

    static func isTest(_ words: [String]) -> Bool {
        guard let head = words.first else { return false }
        let name = (head as NSString).lastPathComponent
        let arguments = Array(words.dropFirst())

        if bareRunners.contains(name) { return true }
        if name.hasSuffix(".sh"), name.lowercased().contains("test") { return true }
        if name.hasPrefix("python"), arguments.first == "-m",
           ["pytest", "unittest"].contains(arguments.dropFirst().first ?? "") { return true }
        if name == "php", arguments.first == "artisan", arguments.dropFirst().first == "test" { return true }
        if name == "make" || name == "gmake" || name == "just" {
            return arguments.contains { !$0.hasPrefix("-") && ($0 == "test" || $0.hasPrefix("test-") || $0.hasSuffix("-test")) }
        }
        if subcommandRunners.contains(head) || subcommandRunners.contains(name) {
            return isTestSubcommand(name: name, arguments)
        }
        return false
    }

    private static func isTestSubcommand(name: String, _ arguments: [String]) -> Bool {
        let positional = arguments.filter { !$0.hasPrefix("-") }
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
        case "gradle", "./gradlew", "mvn", "./mvnw":
            return positional.contains("test") || positional.contains("check")
        default:
            return verb == "test"
        }
    }
}
