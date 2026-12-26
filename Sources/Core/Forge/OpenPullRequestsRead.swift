import Foundation

public enum OpenPullRequestsRead: Sendable, Equatable {
    case open([OpenPullRequest], ownForks: Set<String>)
    case noRemote
    case noService
    case unavailable

    public static let limit = 1_000

    private struct Key: Hashable, Sendable {
        let path: String
        let login: GitHubLogin
    }

    private static let readings = SharedReadings<Key, OpenPullRequestsRead>()

    public static func read(repoPath: String, maxAge: Duration) async -> OpenPullRequestsRead {
        let key = Key(path: repoPath, login: await GitHub.login(forDirectory: repoPath))
        let read = try? await readings.value(for: key, notOlderThan: maxAge) {
            try await ask(repoPath: repoPath)
        }
        return read ?? .unavailable
    }

    private static func ask(repoPath: String) async throws -> OpenPullRequestsRead {
        guard FileManager.default.fileExists(atPath: repoPath) else { return .noService }
        guard isRepository(repoPath) else { return .noRemote }
        let context = try await Git.repositoryContext(in: repoPath)
        guard !context.remoteURLs.isEmpty else { return .noRemote }
        guard context.remoteURLs.contains(where: { ForgeRepository.host(ofRemote: $0) != nil }) else {
            return .noService
        }
        switch await Forge.kind(forDirectory: repoPath) {
        case .gitHub:
            guard let open = try await GitHub.everyOpenPullRequest(repoPath: repoPath, context: context) else {
                return .noService
            }
            return .open(open, ownForks: PullRequestHead.forkRepositories(in: context))
        case .bitbucket:
            let open = try await Bitbucket.everyOpenPullRequest(repoPath: repoPath)
            let remotes = context.remoteURLs.compactMap { ForgeRepository.parse(remoteURL: $0)?.fullName }
            return .open(open, ownForks: Set(remotes))
        }
    }
}

extension OpenPullRequestsRead {
    static func isNamedGitHub(_ remoteURL: String) -> Bool {
        ForgeRepository.host(ofRemote: remoteURL)?.lowercased().contains("github") == true
    }

    private static func isRepository(_ path: String) -> Bool {
        [".git", "HEAD"].contains { FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent($0)) }
    }
}

struct OpenPullRequestPayload: Decodable {
    struct Owner: Decodable { let login: String? }
    struct Repository: Decodable { let name: String? }

    let number: Int
    let headRefName: String
    let headCommit: String?
    let isCrossRepository: Bool?
    let headRepository: Repository?
    let headRepositoryOwner: Owner?

    enum CodingKeys: String, CodingKey {
        case number, headRefName, isCrossRepository, headRepository, headRepositoryOwner
        case headCommit = "headRefOid"
    }

    static let fields = "number,headRefName,headRefOid,isCrossRepository,headRepository,headRepositoryOwner"

    var pullRequest: OpenPullRequest {
        let fork = PullRequestHead.repositoryKey(owner: headRepositoryOwner?.login, name: headRepository?.name)
        return OpenPullRequest(
            number: number, branch: headRefName, headCommit: headCommit,
            forkRepository: isCrossRepository == true ? fork ?? "" : nil
        )
    }
}

extension GitHub {
    static func everyOpenPullRequest(
        repoPath: String, context: GitRepositoryContext
    ) async throws -> [OpenPullRequest]? {
        let arguments = [
            "pr", "list", "--state", "open", "--limit", String(OpenPullRequestsRead.limit),
            "--json", OpenPullRequestPayload.fields,
        ]
        let result = try await run(
            "gh", arguments, cwd: repoPath, timeout: .seconds(20), repositoryContext: context
        )
        guard result.ok else {
            let isNamedGitHub = context.remoteURLs.contains(where: OpenPullRequestsRead.isNamedGitHub)
            if !isNamedGitHub, indicatesNotAGitHubRepository(stderr: result.stderr) { return nil }
            throw GitHubError("gh pr list failed: \(result.stderr.isEmpty ? result.stdout : result.stderr)")
        }
        let found = try JSONDecoder().decode([OpenPullRequestPayload].self, from: Data(result.stdout.utf8))
        guard found.count < OpenPullRequestsRead.limit else {
            throw GitHubError("More pull requests are open than one read can list")
        }
        return found.map(\.pullRequest)
    }
}

extension Bitbucket {
    private static let openPageLimit = 20

    static func everyOpenPullRequest(repoPath: String) async throws -> [OpenPullRequest] {
        let (repository, context) = try await connection(in: repoPath)
        var found: [OpenPullRequest] = []
        for page in 1...openPageLimit {
            let arguments = [
                "api", "\(path(of: repository))/pullrequests",
                "--param", "state=OPEN", "--param", "pagelen=50", "--param", "page=\(page)",
                "--context", context,
            ]
            let result = try await run(arguments, directory: repoPath)
            guard result.ok else { throw shellError(arguments, result: result) }
            let read = try decode(BitbucketPage<BitbucketPullRequestPayload>.self, from: result.stdout)
            found += read.values.compactMap { payload in
                guard let number = payload.id, let branch = payload.source?.branch?.name else { return nil }
                return OpenPullRequest(
                    number: number, branch: branch, headCommit: payload.source?.commit?.hash,
                    forkRepository: payload.isFromFork == true ? payload.sourceRepository?.lowercased() ?? "" : nil
                )
            }
            if read.next == nil { return found }
        }
        throw GitHubReadFailure(reason: .unavailable, message: "More pull requests are open than one read can list.")
    }
}
