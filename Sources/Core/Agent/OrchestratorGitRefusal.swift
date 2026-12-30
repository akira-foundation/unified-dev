import Foundation

struct OrchestratorGitRefusal {
    private typealias Programs = OrchestratorUnaskedPrograms

    private static let deepest = 16
    private static let mostNestedReading = 1_000_000
    private static let costOfAStep = 200

    private var nestedReading = 0

    static func refuses(_ command: String) -> Bool {
        var refusal = OrchestratorGitRefusal()
        return refusal.refuses(command, assignments: [], depth: 0)
    }

    private mutating func hasRoom(toRead length: Int, atDepth depth: Int) -> Bool {
        if depth > 0 { nestedReading += Self.costOfAStep + length }
        return depth < Self.deepest && nestedReading < Self.mostNestedReading
    }

    private mutating func refuses(_ command: String, assignments: [String], depth: Int) -> Bool {
        guard hasRoom(toRead: command.utf8.count, atDepth: depth) else { return true }
        let clauses = OrchestratorShellParser.parse(command).clauses
            + OrchestratorShellParser.parseIntoSubstitutions(command).clauses
        for clause in Set(clauses) where refuses(clause: clause, assignments: assignments, depth: depth) { return true }
        return false
    }

    private mutating func refuses(clause: [String], assignments: [String], depth: Int) -> Bool {
        guard hasRoom(toRead: clause.count, atDepth: depth) else { return true }
        let unkeyed = Self.withoutInput(clause).drop(while: Programs.isKeyword)
        let words = Array(unkeyed.drop(while: OrchestratorShellJudge.isAssignment))
        guard let first = words.first else { return false }
        let assigned = assignments + unkeyed.prefix(unkeyed.count - words.count)
        let head = Programs.name(of: first)
        let rest = Array(words.dropFirst())
        if head == "git" { return refuses(git: rest, assignments: assigned, depth: depth) }
        if head.hasPrefix("git-") {
            return refuses(git: [String(head.dropFirst(4))] + rest, assignments: assigned, depth: depth)
        }
        if head == "find" { return refuses(find: rest, assignments: assigned, depth: depth) }
        if Programs.shells.contains(head) {
            let scripts = Self.scripts(in: rest, takesSeveral: head == "fish")
            return scripts.contains { refuses($0, assignments: assigned, depth: depth + 1) }
        }
        if Programs.scripted.contains(head) {
            let script = rest.first == "--" ? Array(rest.dropFirst()) : rest
            return refuses(script.joined(separator: " "), assignments: assigned, depth: depth + 1)
        }
        guard let wrapped = OrchestratorCommandWrappers.command(of: head, rest) else { return false }
        return refuses(clause: wrapped, assignments: assigned, depth: depth + 1)
    }

    private mutating func refuses(git arguments: [String], assignments: [String], depth: Int) -> Bool {
        guard hasRoom(toRead: arguments.count, atDepth: depth) else { return true }
        let line = OrchestratorGitLine(arguments)
        guard let verb = line.verb else { return false }
        if OrchestratorShellJudge.gitVerbs.contains(verb) { return true }
        let handedOn = line.assignmentsHandedOn(from: assignments)
        if let command = line.commandItRuns {
            let script = Self.script(running: command.first ?? "", with: command.dropFirst())
            return refuses(script, assignments: handedOn, depth: depth + 1)
        }
        guard !OrchestratorUnaskedGit.reads.contains(verb),
              let alias = line.alias(named: verb, assignments: assignments) else { return false }
        if alias.hasPrefix("!") {
            let script = Self.script(running: String(alias.dropFirst()), with: line.operands[...])
            return refuses(script, assignments: handedOn, depth: depth + 1)
        }
        let expanded = Array(OrchestratorShellParser.parse(alias).clauses.joined())
        return refuses(git: line.options + expanded + line.operands, assignments: assignments, depth: depth + 1)
    }

    private mutating func refuses(find arguments: [String], assignments: [String], depth: Int) -> Bool {
        for index in arguments.indices where Programs.findRunners.contains(arguments[index]) {
            let command = Array(arguments[(index + 1)...])
            if refuses(clause: command, assignments: assignments, depth: depth + 1) { return true }
        }
        return false
    }

    private static func withoutInput(_ clause: [String]) -> ArraySlice<String> {
        var words = clause[...]
        while let word = words.first, word.hasPrefix("<") {
            words = words.dropFirst(word == "<" ? 2 : 1)
        }
        return words
    }

    private static func script(running command: String, with arguments: ArraySlice<String>) -> String {
        ([command] + arguments.map(OrchestratorGitLine.quoted)).joined(separator: " ")
    }

    private static func scripts(in arguments: [String], takesSeveral: Bool) -> Set<String> {
        let written = arguments.filter { $0.hasPrefix("--command=") }.map { String($0.dropFirst(10)) }
        let long = arguments.indices.filter { arguments[$0] == "--command" }
        let short = arguments.indices.filter { Programs.hasShortFlag(arguments[$0], in: "c") }
        guard let first = (long.prefix(1) + short.prefix(1)).min() else { return Set(written) }
        let flags = takesSeveral ? long + short : Array(long.prefix(1) + short.prefix(1))
        let following = flags.map { $0 + 1 }.filter(arguments.indices.contains).map { arguments[$0] }
        return Set(written + following + [wordPastOptions(arguments[first...])].compactMap(\.self))
    }

    private static func wordPastOptions(_ arguments: ArraySlice<String>) -> String? {
        var rest = arguments
        while let word = rest.first, word.hasPrefix("-") || word.hasPrefix("+") {
            if word == "--" { return rest.dropFirst().first }
            let namesAnOption = !word.hasPrefix("--") && word.contains { "oO".contains($0) }
            rest = rest.dropFirst(namesAnOption ? 2 : 1)
        }
        return rest.first
    }
}
