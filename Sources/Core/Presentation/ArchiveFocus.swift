public enum ArchiveFocus {
    public enum Next: Sendable {
        case unchanged
        case otherShield
        case previousHolder
    }

    public static func next(
        shieldHeldIt: Bool, isUnclaimed: Bool, anotherShieldStands: Bool, holderIsInWindow: Bool
    ) -> Next {
        guard shieldHeldIt, isUnclaimed else { return .unchanged }
        if anotherShieldStands { return .otherShield }
        return holderIsInWindow ? .previousHolder : .unchanged
    }
}
