import Foundation

enum GitHubHostsFile {
    static let publicHost = "github.com"

    static func directory(environment: [String: String]) -> URL {
        if let chosen = environment[GitHubLogin.directoryVariable], !chosen.isEmpty { return URL(filePath: chosen) }
        if let configuration = environment["XDG_CONFIG_HOME"], !configuration.isEmpty {
            return URL(filePath: configuration).appending(path: "gh")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/gh")
    }

    static func hosts(in directory: URL) throws -> Set<String> {
        let file = directory.appending(path: "hosts.yml")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return Set(try String(contentsOf: file, encoding: .utf8).split(whereSeparator: \.isNewline).compactMap { line in
            guard line.first?.isWhitespace == false, line.first != "#", let colon = line.lastIndex(of: ":") else { return nil }
            return line[..<colon].trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
        })
    }

    static func hostsHoldingTokens(in directory: URL) -> Set<String> {
        guard let contents = try? String(
            contentsOf: directory.appending(path: "hosts.yml"), encoding: .utf8
        ) else { return [] }
        var host: String?
        var holding: Set<String> = []
        for line in contents.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard line.first?.isWhitespace == true else {
                host = trimmed.hasSuffix(":") ? String(trimmed.dropLast()) : nil
                continue
            }
            guard let host, trimmed.hasPrefix("oauth_token:") else { continue }
            let value = trimmed.dropFirst("oauth_token:".count).trimmingCharacters(in: .whitespaces)
            if !value.isEmpty, value != "\"\"", value != "''" { holding.insert(host) }
        }
        return holding
    }
}
