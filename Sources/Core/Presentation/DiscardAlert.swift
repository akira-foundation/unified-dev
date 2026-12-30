import Foundation

public struct DiscardAlert: Equatable, Sendable {
    public enum Role: Equatable, Sendable {
        case destructive
        case cancel
    }

    public struct Action: Equatable, Sendable {
        public let label: String
        public let role: Role

        public var confirms: Bool { role == .destructive }

        public init(label: String, role: Role) {
            self.label = label
            self.role = role
        }
    }

    public let title: String
    public let message: String
    public let note: String?
    public let actions: [Action]
    public let losesTypedText: Bool

    public var returnKey: Action? { losesTypedText ? nil : actions.first }

    public static let confirm = Action(label: "Discard", role: .destructive)
    public static let cancel = Action(label: "Cancel", role: .cancel)
    public static let dismiss = Action(label: "OK", role: .cancel)

    public var body: String {
        [message, note].compactMap { $0 }.joined(separator: "\n\n")
    }

    public var canConfirm: Bool {
        actions.contains { $0.confirms }
    }

    public static func hunk(_ hunk: DiffHunk, path: String, staged: HunkDiscard.Staged, takesComment: Bool) -> DiscardAlert {
        let allowed = HunkDiscard.canConfirm(staged)
        let losesComment = allowed && takesComment
        let losses = HunkDiscard.losses(of: hunk, staged: staged)
        return DiscardAlert(
            title: HunkDiscard.question(path: path, staged: staged),
            message: warning(losses, ofComment: losesComment),
            note: allowed ? HunkDiscard.note(staged) : nil,
            actions: allowed ? [confirm, cancel] : [dismiss],
            losesTypedText: losesComment
        )
    }

    private static func warning(_ losses: String, ofComment losesComment: Bool) -> String {
        losesComment ? losses + " " + ReviewCommentDiscard.mayGoToo : losses
    }

    public static func edits(to filename: String) -> DiscardAlert {
        asking(
            "Discard your edits to \(filename)?",
            losing: "The file on disk replaces what you typed.",
            confirm: "Discard and Reload",
            keep: "Keep Editing"
        )
    }

    public static let diffEdit = asking(
        DiffEdit.Discard.title,
        losing: DiffEdit.Discard.message,
        confirm: DiffEdit.Discard.confirmLabel,
        keep: DiffEdit.Discard.cancelLabel
    )

    public static func comment(_ question: ReviewCommentDiscard) -> DiscardAlert {
        asking(
            question.title,
            losing: question.message,
            confirm: question.confirmLabel,
            keep: question.cancelLabel
        )
    }

    private static func asking(
        _ title: String, losing message: String, confirm: String, keep: String
    ) -> DiscardAlert {
        DiscardAlert(
            title: title,
            message: message,
            note: nil,
            actions: [Action(label: confirm, role: .destructive), Action(label: keep, role: .cancel)],
            losesTypedText: true
        )
    }

    public static func file(_ file: ChangedFile, base: String, hasDraft: Bool, hasComment: Bool) -> DiscardAlert {
        DiscardAlert(
            title: FileBarControls.discardQuestion(path: file.path),
            message: warning(FileDiscard.losses(of: file, base: base, hasDraft: hasDraft), ofComment: hasComment),
            note: nil,
            actions: [confirm, cancel],
            losesTypedText: hasDraft || hasComment
        )
    }
}
