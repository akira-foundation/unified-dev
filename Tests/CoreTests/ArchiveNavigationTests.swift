import Testing
@testable import Core

@Suite("Archive navigation")
struct ArchiveNavigationTests {
    private let archived = WorkspaceID("w1")
    private let other = WorkspaceID("w2")

    @Test("the window on the archived workspace goes to Home")
    func theOpenWorkspaceLeaves() {
        #expect(
            ArchiveNavigation.destination(
                leaving: .workspace(archived), archiving: archived, at: .archived
            ) == .home
        )
    }

    @Test("a child of the archived workspace leaves with it")
    func childrenLeaveToo() {
        let subagent = SidebarSelection.subagent(archived, SubagentID("s1"))
        let crew = SidebarSelection.crew(archived, SessionID("c1"))
        #expect(ArchiveNavigation.destination(leaving: subagent, archiving: archived, at: .archived) == .home)
        #expect(ArchiveNavigation.destination(leaving: crew, archiving: archived, at: .archived) == .home)
    }

    @Test("a window that moved to another workspace stays there")
    func anotherWorkspaceIsLeftAlone() {
        #expect(ArchiveNavigation.destination(leaving: .workspace(other), archiving: archived, at: .archived) == nil)
        #expect(
            ArchiveNavigation.destination(
                leaving: .subagent(other, SubagentID("s1")), archiving: archived, at: .archived
            ) == nil
        )
        #expect(
            ArchiveNavigation.destination(
                leaving: .crew(other, SessionID("c1")), archiving: archived, at: .archived
            ) == nil
        )
    }

    @Test("a window on no workspace is not moved")
    func destinationsWithNoWorkspaceAreLeftAlone() {
        #expect(ArchiveNavigation.destination(leaving: .home, archiving: archived, at: .archived) == nil)
        #expect(ArchiveNavigation.destination(leaving: .ask, archiving: archived, at: .archived) == nil)
    }

    @Test("the archived reader is not what this moves")
    func theArchivedReaderStays() {
        #expect(ArchiveNavigation.destination(leaving: .archived(archived), archiving: archived, at: .archived) == nil)
    }

    @Test("asking again after the window has left answers nothing")
    func askingTwiceMovesOnce() {
        var selection = SidebarSelection.workspace(archived)
        if let first = ArchiveNavigation.destination(leaving: selection, archiving: archived, at: .archived) {
            selection = first
        }
        #expect(selection == .home)
        #expect(ArchiveNavigation.destination(leaving: selection, archiving: archived, at: .archived) == nil)
    }

    @Test("the window stays on the workspace while its archive may still ask or be refused")
    func anArchiveThatMayStillAskMovesNothing() {
        let open: [SidebarSelection] = [
            .workspace(archived), .subagent(archived, SubagentID("s1")), .crew(archived, SessionID("c1")),
        ]
        for selection in open {
            #expect(ArchiveNavigation.destination(leaving: selection, archiving: archived, at: .mayStillAsk) == nil)
        }
    }

    @Test("a second question about the open workspace is asked by the window, which is always there")
    func aSecondQuestionAboutTheOpenWorkspace() {
        #expect(ArchiveNavigation.asksInTheWindow(from: .workspace(archived), archiving: archived))
        #expect(ArchiveNavigation.asksInTheWindow(from: .crew(archived, SessionID("c1")), archiving: archived))
    }

    @Test("a second question about a workspace that is not open is asked where the archive started")
    func aSecondQuestionAboutAnotherWorkspace() {
        #expect(!ArchiveNavigation.asksInTheWindow(from: .home, archiving: archived))
        #expect(!ArchiveNavigation.asksInTheWindow(from: .workspace(other), archiving: archived))
    }

    @Test("a workspace being archived takes no commands while the window still shows it")
    func anArchivingWorkspaceTakesNoCommands() {
        let crew = SidebarSelection.crew(archived, SessionID("c1"))
        #expect(ArchiveNavigation.commanded(by: .workspace(archived), archiving: [archived]) == nil)
        #expect(ArchiveNavigation.commanded(by: crew, archiving: [archived]) == nil)
        #expect(ArchiveNavigation.commanded(by: .workspace(archived), archiving: []) == archived)
        #expect(ArchiveNavigation.commanded(by: .workspace(other), archiving: [archived]) == other)
        #expect(ArchiveNavigation.commanded(by: .home, archiving: [archived]) == nil)
    }
}
