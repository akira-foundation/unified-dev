import Foundation

public enum ArchiveNavigation {
    public enum Stage: Sendable {
        case mayStillAsk
        case archived
    }

    public static func destination(
        leaving selection: SidebarSelection, archiving id: WorkspaceID, at stage: Stage
    ) -> SidebarSelection? {
        guard stage == .archived, selection.workspaceID == id else { return nil }
        return .home
    }

    public static func asksInTheWindow(from start: SidebarSelection, archiving id: WorkspaceID) -> Bool {
        start.workspaceID == id
    }

    public static func commanded(
        by selection: SidebarSelection, archiving: Set<WorkspaceID>
    ) -> WorkspaceID? {
        selection.workspaceID.flatMap { archiving.contains($0) ? nil : $0 }
    }
}
