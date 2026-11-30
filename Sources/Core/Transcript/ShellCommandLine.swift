import Foundation

public struct ShellCommandLine: Sendable, Equatable {
    public enum Operator: String, Sendable, Equatable {
        case and = "&&"
        case or = "||"
        case pipe = "|"
        case sequence = ";"
        case background = "&"
    }

    public struct Segment: Sendable, Equatable {
        public let words: [String]
        public let following: Operator?
    }

    public let segments: [Segment]

    public init(_ text: String) {
        var splitter = ShellLineSplitter(Array(text))
        segments = splitter.run()
    }

    public func pipefail(before index: Int) -> Bool {
        setting(before: index) { Self.optionSetting("pipefail", $0) }
    }

    public func errexit(before index: Int) -> Bool {
        setting(before: index) { Self.optionSetting("errexit", $0) ?? Self.errexitFlag($0) }
    }

    public func exitSpeaks(forSegmentAt index: Int) -> Bool {
        let pipefail = pipefail(before: index)
        return segments[index...].compactMap(\.following).allSatisfy { $0 == .and || ($0 == .pipe && pipefail) }
    }

    private func setting(before index: Int, _ read: ([String]) -> Bool?) -> Bool {
        segments[..<min(index, segments.count)].reversed().compactMap { read($0.words) }.first ?? false
    }

    private static func optionSetting(_ option: String, _ words: [String]) -> Bool? {
        guard words.first == "set" else { return nil }
        return zip(words.dropFirst(), words.dropFirst(2)).reversed()
            .first { flag, value in value == option && flag.contains("o") && !flag.hasPrefix("--") }
            .map { flag, _ in flag.hasPrefix("-") }
    }

    private static func errexitFlag(_ words: [String]) -> Bool? {
        guard words.first == "set" else { return nil }
        return words.dropFirst().reversed()
            .first { flag in
                flag.count > 1 && !flag.hasPrefix("--") && (flag.hasPrefix("-") || flag.hasPrefix("+"))
                    && flag.contains("e")
            }
            .map { $0.hasPrefix("-") }
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "/bin/sh", "/bin/bash", "/bin/zsh"]

    public var innerScript: String? {
        guard segments.count == 1, let words = segments.first?.words, words.count >= 3,
              Self.shells.contains(words[0]) else { return nil }
        let flags = words.dropFirst().prefix { $0.hasPrefix("-") }
        guard flags.contains(where: { $0.contains("c") }), words.count == flags.count + 2 else { return nil }
        return words.last
    }

    private static let wrappers: Set<String> = [
        "time", "env", "nice", "command", "exec", "caffeinate", "xcrun", "nohup", "timeout", "gtimeout",
    ]
    private static let durationWrappers: Set<String> = ["timeout", "gtimeout"]
    private static let wrapperFlagsWithValues: Set<String> = ["-u", "-n", "-k", "-s", "-S", "-C", "--unset", "--signal"]
    private static let launchers: [[String]] = [
        ["bunx"], ["npx"], ["pnpx"], ["pnpm", "exec"], ["uv", "run"], ["poetry", "run"],
        ["pipenv", "run"], ["bundle", "exec"], ["hatch", "run"], ["pdm", "run"],
    ]
    private static let launcherFlagsWithValues: Set<String> = ["-p", "--package", "--with", "--python"]

    static func program(_ words: [String]) -> [String] {
        var rest = ArraySlice(words)
        while let next = droppingPrefix(rest) { rest = next }
        return Array(rest)
    }

    private static func droppingPrefix(_ rest: ArraySlice<String>) -> ArraySlice<String>? {
        guard let head = rest.first else { return nil }
        if OrchestratorShellJudge.isAssignment(head) { return rest.dropFirst() }
        if wrappers.contains(head) {
            let afterFlags = droppingFlags(rest.dropFirst(), valued: wrapperFlagsWithValues)
            return durationWrappers.contains(head) ? afterFlags.dropFirst() : afterFlags
        }
        return launchers.first { rest.starts(with: $0) }
            .map { droppingFlags(rest.dropFirst($0.count), valued: launcherFlagsWithValues) }
    }

    static func droppingFlags(_ words: ArraySlice<String>, valued: Set<String>) -> ArraySlice<String> {
        var rest = words
        while let flag = rest.first, flag.hasPrefix("-") {
            rest = rest.dropFirst(valued.contains(flag) ? 2 : 1)
        }
        return rest
    }
}
