import Foundation

public struct ShellCommandLine: Sendable, Equatable {
    public enum Operator: Sendable, Equatable {
        case and
        case or
        case pipe
        case sequence
        case background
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

    public func exitDecides(forSegmentAt index: Int) -> Bool {
        let pipefail = pipefail(before: index)
        let after = segments[index...].compactMap(\.following)
        return after.allSatisfy { $0 == .and || ($0 == .pipe && pipefail) }
            && !segments[..<index].contains { $0.following == .or }
            && !segments.contains { Self.endsTheLine.contains($0.words.first ?? "") }
    }

    private static let endsTheLine: Set<String> = ["trap", "exit", "return"]

    private func setting(before index: Int, _ read: ([String]) -> Bool?) -> Bool {
        let ran = segments.indices.prefix(min(index, segments.count)).filter { position in
            position == 0 || segments[position - 1].following == .sequence
        }
        return ran.reversed().compactMap { read(segments[$0].words) }.first ?? false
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

    public var innerScript: String? {
        guard segments.count == 1, let segment = segments.first, segment.following == nil,
              segment.words.count >= 3,
              OrchestratorShellJudge.shells.contains((segment.words[0] as NSString).lastPathComponent) else { return nil }
        let words = segment.words
        let flags = words.dropFirst().prefix { $0.hasPrefix("-") }
        guard flags.contains(where: { $0.contains("c") }), words.count == flags.count + 2 else { return nil }
        return words.last
    }

    private static let wrappers: Set<String> = [
        "time", "env", "nice", "command", "exec", "caffeinate", "xcrun", "nohup", "timeout", "gtimeout", "sudo",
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
        if head == "command", let flag = rest.dropFirst().first, flag == "-v" || flag == "-V" { return nil }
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
