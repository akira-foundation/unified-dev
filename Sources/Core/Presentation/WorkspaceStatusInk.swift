public enum WorkspaceStatusInk: Equatable, Sendable {
    case running
    case meaning(PaletteMeaning)
    case secondary
    case tertiary

    public init(_ status: WorkspaceStatus) {
        self = switch status {
        case .running: .running
        case .unread, .pullRequestOpen: .meaning(.news)
        case .setupFailed, .checksRunning: .meaning(.warning)
        case .awaitingPermission, .conflicted, .checksFailing: .meaning(.negative)
        case .checksPassed: .meaning(.positive)
        case .merged: .meaning(.merged)
        case .changed: .secondary
        case .settingUp, .closed, .draft, .clean: .tertiary
        }
    }
}
