import Foundation

public enum ArchiveFocus {
    public enum Next: Sendable {
        case unchanged
        case otherShield
        case previousHolder
    }

    public static func next(
        isUnclaimed: Bool, anotherShieldStands: Bool, holderIsInWindow: Bool
    ) -> Next {
        guard isUnclaimed else { return .unchanged }
        if anotherShieldStands { return .otherShield }
        return holderIsInWindow ? .previousHolder : .unchanged
    }

    public static func disablesPane(isArchiving: Bool, shieldHasTakenKeyboard: Bool) -> Bool {
        isArchiving && shieldHasTakenKeyboard
    }

    public static func selection(_ kept: NSRange?, inTextOfLength length: Int) -> NSRange? {
        guard let kept, kept.location != NSNotFound, NSMaxRange(kept) <= length else { return nil }
        return kept
    }
}
