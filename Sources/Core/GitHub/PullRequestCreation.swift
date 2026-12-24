import Foundation

enum PullRequestCreation {
    static func opened(_ pullRequestURL: String, by call: TranscriptToolCall) -> Bool {
        guard let result = call.result, !result.isError, isCreation(call),
              let link = result.firstPullRequestLink else { return false }
        return normalised(link) == normalised(pullRequestURL)
    }

    static func isCreation(_ call: TranscriptToolCall) -> Bool {
        isCreation(toolName: call.name, command: call.isShell ? call.command : nil)
    }

    static func isCreation(toolName: String, command: String?) -> Bool {
        if toolName.hasSuffix("create_pull_request") { return true }
        return command.map(isCreation) ?? false
    }

    private static let forgeCommands: Set<String> = ["gh", "bkt"]

    static func isCreation(_ command: String) -> Bool {
        let line = ShellCommandLine(command)
        if let inner = line.innerScript { return isCreation(inner) }
        return line.segments.indices.contains { index in
            isCreating(ShellCommandLine.program(line.segments[index].words)) && line.exitDecides(forSegmentAt: index)
        }
    }

    private static let notCreating: Set<String> = ["--help", "-h", "--dry-run", "--web", "-w"]

    private static func isCreating(_ words: [String]) -> Bool {
        guard let head = words.first.map({ ($0 as NSString).lastPathComponent }),
              forgeCommands.contains(head), !words.contains(where: notCreating.contains) else { return false }
        let arguments = words.dropFirst()
        return zip(arguments, arguments.dropFirst()).contains { $0 == "pr" && $1 == "create" }
    }

    static func firstLink(in text: String) -> String? {
        text.firstMatch(of: /https?:\/\/[^\s"'<>()]+\/(?:pull|pull-requests)\/\d+/.ignoresCase()).map { String($0.output) }
    }

    private static func normalised(_ url: String) -> String {
        var text = url.lowercased()
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }
}
