public enum ArchiveFocus {
    public static func returnsKeyboard(shieldHeldIt: Bool, isUnclaimed: Bool, ownerIsInWindow: Bool) -> Bool {
        shieldHeldIt && isUnclaimed && ownerIsInWindow
    }
}
