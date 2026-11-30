import Foundation

extension Git {
    public static func headCommitDate(of path: String) async -> Date? {
        guard let result = try? await run(["log", "-1", "--format=%ct", "HEAD"], in: path), result.ok else { return nil }
        return parseCommitTime(result.trimmed)
    }

    static func parseCommitTime(_ text: String) -> Date? {
        TimeInterval(text).map(Date.init(timeIntervalSince1970:))
    }
}
