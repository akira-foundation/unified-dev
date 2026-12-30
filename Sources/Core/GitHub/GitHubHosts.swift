import Foundation

enum GitHubHosts {
    @TaskLocal static var sshConfigurationOverride: (@Sendable (_ host: String) async -> String?)?

    static func serve(anyOf remoteURLs: [String], in repoPath: String) async throws -> Bool {
        let known = try await knownToGh(in: repoPath)
        func isServed(_ host: String) -> Bool { isNamedGitHub(host) || known.contains(host.lowercased()) }

        if remoteURLs.compactMap(ForgeRepository.host(ofRemote:)).contains(where: isServed) { return true }
        for host in try await addressed(in: repoPath) where isServed(host) { return true }
        return false
    }

    static func isNamedGitHub(_ host: String) -> Bool {
        let host = host.lowercased()
        return host.contains("github") || host.hasSuffix(".ghe.com")
    }

    static func hostName(inSSHConfiguration output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2, parts[0].lowercased() == "hostname" { return String(parts[1]) }
        }
        return nil
    }

    private static func knownToGh(in repoPath: String) async throws -> Set<String> {
        let environment = ProcessInfo.processInfo.environment
        let directory = await GitHub.login(forDirectory: repoPath).directory
            ?? GitHubHostsFile.directory(environment: environment)
        let chosen = environment["GH_HOST"].map { Set([$0.lowercased()]) } ?? []
        return try GitHubHostsFile.hosts(in: directory).union(chosen)
    }

    private static func addressed(in repoPath: String) async throws -> Set<String> {
        let arguments = ["remote", "-v"]
        let result = try await Git.run(arguments, in: repoPath)
        guard result.ok else { throw Git.error(arguments, result.status, result.stderr, result.stdout) }
        let remotes = Set(result.stdout.split(whereSeparator: \.isNewline).compactMap { line in
            line.split(separator: "\t").dropFirst().first?.split(separator: " ").first.map(String.init)
        })
        var hosts = Set(remotes.compactMap(ForgeRepository.host(ofRemote:)))
        for ssh in remotes.compactMap({ SSHRemote(remote: $0) }) {
            hosts.insert(try await sshHostName(of: ssh.host))
        }
        return hosts
    }

    private static func sshHostName(of host: String) async throws -> String {
        if let sshConfigurationOverride {
            return await sshConfigurationOverride(host).flatMap(hostName(inSSHConfiguration:)) ?? host
        }
        let result = try await Shell.run("ssh", ["-G", "--", host], timeout: .seconds(10))
        return result.ok ? hostName(inSSHConfiguration: result.stdout) ?? host : host
    }
}
