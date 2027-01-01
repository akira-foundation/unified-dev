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
        let contents: String
        do {
            contents = try String(contentsOf: directory.appending(path: "hosts.yml"), encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return Set(contents.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.first?.isWhitespace == false, line.first != "#",
                  let end = line.firstRange(of: /:(\s|$)/)?.lowerBound else { return nil }
            return line[..<end].trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).lowercased()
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
