import Foundation

public struct SectionNote: Sendable, Hashable {
    public enum Tone: Sendable, Hashable {
        case secondary
        case negative
    }

    public let text: String
    public let tone: Tone

    public init(_ text: String, tone: Tone) {
        self.text = text
        self.tone = tone
    }
}

public struct SectionNotes: Sendable, Equatable {
    public let rows: [SectionNote]

    public static let none = SectionNotes(rows: [])

    public static func inCard(_ notes: [SectionNote?]) -> SectionNotes {
        SectionNotes(rows: notes.compactMap(\.self).filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    }

    public static func agentAccount(failure: String?) -> SectionNotes {
        inCard([failure.map { SectionNote($0, tone: .negative) }])
    }

    public static func profileDeletion(refusal: String?) -> SectionNotes {
        inCard([refusal.map { SectionNote($0, tone: .secondary) }])
    }
}
