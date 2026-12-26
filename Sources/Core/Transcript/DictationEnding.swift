import Foundation

public enum DictationEnding: Equatable, Sendable {
    case asked
    case byItself(failure: String?)

    private struct Reason: Hashable {
        var domain: String
        var code: Int
    }

    private static let cancelled = Reason(domain: "kAFAssistantErrorDomain", code: 216)
    private static let nothingHeard = Reason(domain: "kAFAssistantErrorDomain", code: 1110)
    private static let requestCancelled = Reason(domain: "kLSRErrorDomain", code: 301)
    private static let ordinary: Set<Reason> = [cancelled, nothingHeard, requestCancelled]

    public static func of(isListening: Bool, error: (any Error)?) -> DictationEnding {
        guard isListening else { return .asked }
        return .byItself(failure: error.flatMap(failure))
    }

    private static func failure(_ error: any Error) -> String? {
        let reported = error as NSError
        guard !ordinary.contains(Reason(domain: reported.domain, code: reported.code)) else { return nil }
        return "Dictation stopped: \(reported.localizedDescription)"
    }
}
