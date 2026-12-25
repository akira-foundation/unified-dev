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
}
