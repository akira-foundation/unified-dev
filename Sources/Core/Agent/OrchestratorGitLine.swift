import Foundation

struct OrchestratorGitLine {
    static let optionsTakingAWord: Set<String> = [
        "-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env", "--attr-source",
        "--shallow-file",
    ]
    private static let settingList = "GIT_CONFIG_PARAMETERS"
    private static let settingName = "GIT_CONFIG_KEY_"
    private static let settingValue = "GIT_CONFIG_VALUE_"
    private static let verbsThatRunACommand = ["submodule": "foreach", "bisect": "run"]

    let options: [String]
    let verb: String?
    let operands: [String]

    init(_ arguments: [String]) {
        var index = 0
        while index < arguments.count, arguments[index].hasPrefix("-") {
            index += Self.optionsTakingAWord.contains(arguments[index]) ? 2 : 1
        }
        index = min(index, arguments.count)
        options = Array(arguments[..<index])
        verb = index < arguments.count ? arguments[index] : nil
        operands = Array(arguments.dropFirst(index + 1))
    }

    var commandItRuns: [String]? {
        guard let verb, let marker = Self.verbsThatRunACommand[verb], let start = operands.firstIndex(of: marker) else {
            return nil
        }
        return Array(operands[(start + 1)...].drop { $0.hasPrefix("-") })
    }

    func alias(named name: String, assignments: [String]) -> String? {
        let names = ["alias.\(name)", "alias.\(name).command"].map { $0.lowercased() }
        return settings(assignments).last { names.contains($0.name.lowercased()) }?.value
    }

    func assignmentsHandedOn(from assignments: [String]) -> [String] {
        let written = settingsWritten(Self.variables(assignments))
        guard !written.isEmpty else { return assignments }
        let listed = written.map { Self.quoted("\($0.name)=\($0.value)") }.joined(separator: " ")
        return assignments + ["\(Self.settingList)=\(listed)"]
    }

    static func quoted(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func variables(_ assignments: [String]) -> [String: String] {
        Dictionary(assignments.compactMap(pair)) { $1 }
    }

    private func settings(_ assignments: [String]) -> [(name: String, value: String)] {
        let variables = Self.variables(assignments)
        let numbered = variables.keys.filter { $0.hasPrefix(Self.settingName) }
            .compactMap { Int($0.dropFirst(Self.settingName.count)) }.sorted()
            .compactMap { index -> (name: String, value: String)? in
                guard let name = variables["\(Self.settingName)\(index)"] else { return nil }
                return variables["\(Self.settingValue)\(index)"].map { (name, $0) }
            }
        return numbered + settingsWritten(variables)
    }

    private func settingsWritten(_ variables: [String: String]) -> [(name: String, value: String)] {
        OrchestratorShellParser.parse(variables[Self.settingList] ?? "").clauses.joined().compactMap(Self.pair)
            + options.indices.compactMap { setting(at: $0, variables: variables) }
    }

    private func setting(at index: Int, variables: [String: String]) -> (name: String, value: String)? {
        let following = index + 1 < options.count ? options[index + 1] : ""
        if options[index] == "-c" { return Self.pair(following) }
        let written = options[index] == "--config-env" ? "--config-env=" + following : options[index]
        guard written.hasPrefix("--config-env="), let named = Self.pair(String(written.dropFirst(13))) else { return nil }
        return variables[named.value].map { (named.name, $0) }
    }

    private static func pair(_ word: String) -> (name: String, value: String)? {
        guard let equals = word.firstIndex(of: "=") else { return nil }
        return (String(word[..<equals]), String(word[word.index(after: equals)...]))
    }
}
