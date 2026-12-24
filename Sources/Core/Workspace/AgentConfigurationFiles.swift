import Foundation

enum AgentConfigurationFiles {
    static let atTheRoot = [".mcp.json", ".mcp.jsonc"]
    static let folders = [".claude", ".codex", ".grok", ".agents", ".agent", ".gemini", ".cursor"]
    static let extensions = ["json", "jsonc", "toml", "rules"]
    static let mostBytes = 1_000_000
    static let mostEntries = 5_000
    private static let ownCheckouts = ".claude/worktrees"

    static func read(in root: String) -> (programs: [FolderProgram], unreadable: [String]) {
        var programs: [FolderProgram] = []
        var unreadable: [String] = []
        for path in atTheRoot {
            read(path, in: root, programs: &programs, unreadable: &unreadable)
        }
        for folder in folders {
            for path in paths(in: folder, of: root, unreadable: &unreadable) {
                read(path, in: root, programs: &programs, unreadable: &unreadable)
            }
        }
        return (programs, unreadable)
    }

    private static func read(
        _ path: String, in root: String, programs: inout [FolderProgram], unreadable: inout [String]
    ) {
        switch FileReading.of("\(root)/\(path)", atMost: mostBytes) {
        case .absent: return
        case .unreadable: unreadable.append("\(path) cannot be read")
        case .contents(let data) where path.lowercased().hasSuffix(".md") && !configures(data): return
        case .contents(let data): programs.append(.file(.agent, path, data))
        }
    }

    private static func configures(_ document: Data) -> Bool {
        let text = String(decoding: document, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        guard text.hasPrefix("---"), let end = text.dropFirst(3).range(of: "\n---") else { return false }
        return ["hooks", "mcpServers", "\\"].contains { text[..<end.lowerBound].contains($0) }
    }

    private static func paths(in top: String, of root: String, unreadable: inout [String]) -> [String] {
        var waiting = [top]
        var found: [String] = []
        var seen = 0
        while let folder = waiting.popLast() {
            let full = "\(root)/\(folder)"
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory) else {
                if FileReading.of(full, atMost: 0) == .unreadable { unreadable.append("\(folder) cannot be read") }
                continue
            }
            guard isDirectory.boolValue else {
                if (extensions + ["md"]).contains((folder as NSString).pathExtension.lowercased()) { found.append(folder) }
                continue
            }
            guard folder != ownCheckouts else { continue }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: full) else {
                unreadable.append("\(folder) cannot be listed")
                continue
            }
            seen += names.count
            guard seen <= mostEntries else {
                unreadable.append("\(top) holds too many files")
                break
            }
            waiting += names.map { "\(folder)/\($0)" }
        }
        return found.sorted()
    }
}
