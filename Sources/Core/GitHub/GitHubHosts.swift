import Foundation

enum GitHubHosts {
    @TaskLocal static var sshConfigurationOverride: (@Sendable (_ destination: String) async -> ShellResult)?

    static func serve(
        anyOf remoteURLs: [String], in repoPath: String,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async throws -> Bool {
        let written = remoteURLs.compactMap(ForgeRepository.host(ofRemote:))
        if written.contains(where: isNamedGitHub) { return true }

        let login = await GitHub.login(forDirectory: repoPath)
        guard login.acceptsSignIn else { throw GitHubError("The GitHub account of this project could not be read") }
        let hasEnterpriseToken = GitHubLogin.enterpriseTokenVariables.contains { environment[$0]?.isEmpty == false }
        if login == .thisMac, hasEnterpriseToken { return true }

        let known = try GitHubHostsFile.hosts(in: GitHubHostsFile.directory(environment: login.applied(to: environment)))
            .union(environment["GH_HOST"].map { [$0.lowercased()] } ?? [])
        if written.contains(where: { known.contains($0.lowercased()) }) { return true }

        let reached = try await addressed(in: repoPath)
        if reached.contains(where: { isNamedGitHub($0) || known.contains($0) }) { return true }
        if reached.subtracting(written.map { $0.lowercased() }).contains(where: { SSHRemote(host: $0).isBitbucket }) {
            throw GitHubError("A remote reaches Bitbucket through another address")
        }
        return false
    }

    static func isNamedGitHub(_ host: String) -> Bool {
        let host = host.lowercased()
        return host.contains("github") || host.hasSuffix(".ghe.com")
    }

    static func sshDestination(of remote: String) -> String? {
        guard let ssh = SSHRemote(remote: remote) else { return nil }
        if remote.contains("://") {
            guard let url = URL(string: remote), let host = url.host else { return nil }
            let destination = url.user.map { "\($0)@\(host)" } ?? host
            return ssh.port.map { "ssh://\(destination):\($0)" } ?? destination
        }
        guard let open = remote.firstIndex(of: "["), let close = remote.firstIndex(of: "]"), open < close else {
            return remote.firstIndex(of: ":").map { String(remote[..<$0]) }
        }
        return "ssh://" + remote[..<open] + remote[remote.index(after: open)..<close]
    }

    private static func addressed(in repoPath: String) async throws -> Set<String> {
        let arguments = ["remote", "-v"]
        let result = try await Git.run(arguments, in: repoPath)
        guard result.ok else { throw Git.error(arguments, result.status, result.stderr, result.stdout) }
        let remotes = Set(result.stdout.split(whereSeparator: \.isNewline).compactMap { line in
            line.split(separator: "\t").dropFirst().first?.split(separator: " ").first.map(String.init)
        })
        var hosts = Set(remotes.compactMap(ForgeRepository.host(ofRemote:)).map { $0.lowercased() })
        for destination in Set(remotes.compactMap(sshDestination(of:))) {
            hosts.insert(try await sshHostName(of: destination))
        }
        return hosts
    }

    static func sshHostName(of destination: String) async throws -> String {
        let result = if let sshConfigurationOverride {
            await sshConfigurationOverride(destination)
        } else {
            try await Shell.run("ssh", ["-G", "--", destination], timeout: .seconds(10))
        }
        guard result.ok, let host = SSHRemote.settings(inConfiguration: result.stdout)["hostname"] else {
            throw GitHubError("ssh could not say which host a remote reaches")
        }
        return host.lowercased()
    }
}
