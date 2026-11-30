import Foundation

extension Git {
    public static func commitDate(of path: String, revision: String = "HEAD") async -> Date? {
        guard (try? validate(ref: revision, label: "revision")) != nil,
              let result = try? await run(["log", "-1", "--format=%ct", revision, "--"], in: path),
              result.ok else { return nil }
        return parseCommitTime(result.trimmed)
    }

    public static func lastCommitDate(of path: String, pullRequestHead: String?) async -> Date? {
        let local = await commitDate(of: path)
        guard let pullRequestHead else { return local }
        guard let published = await commitDate(of: path, revision: pullRequestHead) else {
            return (try? await headSHA(of: path)) == pullRequestHead ? local : nil
        }
        return [local, published].compactMap(\.self).max()
    }

    static func parseCommitTime(_ text: String) -> Date? {
        TimeInterval(text).map(Date.init(timeIntervalSince1970:))
    }
}
