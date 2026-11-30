import Foundation

enum PullRequestCreation {
    static func opened(_ number: Int, by call: TranscriptToolCall) -> Bool {
        guard let result = call.result, !result.isError, !result.isRefused, isCreation(call) else { return false }
        let named = numbers(in: result.text)
        return named.isEmpty || named.contains(number)
    }

    static func isCreation(_ call: TranscriptToolCall) -> Bool {
        if call.name.hasSuffix("create_pull_request") { return true }
        guard call.isShell, let command = call.command else { return false }
        return isCreation(command)
    }

    static func isCreation(_ command: String) -> Bool {
        let line = ShellCommandLine(command)
        if let inner = line.innerScript { return isCreation(inner) }
        return line.segments.contains { segment in
            let words = ShellCommandLine.program(segment.words).filter { !$0.hasPrefix("-") }
            guard let head = words.first.map({ ($0 as NSString).lastPathComponent }) else { return false }
            return ["gh", "bkt"].contains(head) && words.dropFirst().starts(with: ["pr", "create"])
        }
    }

    static func numbers(in text: String) -> Set<Int> {
        Set(text.matches(of: /\/(?:pull|pull-requests)\/(\d+)/).compactMap { Int($0.output.1) })
    }
}
