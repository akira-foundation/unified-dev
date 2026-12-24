import Testing
@testable import Core

@Suite("Terminal launch watch")
struct TerminalLaunchWatchTests {
    private static let shell: Int32 = 100

    private static let start = ContinuousClock.now

    private static func ends(
        every interval: Int = 2, reading: (Int) -> TerminalLaunchReading
    ) -> Int? {
        var watch = TerminalLaunchWatch()
        return stride(from: 0, through: 600, by: interval).first {
            watch.isOver(after: reading($0), at: start + .seconds($0))
        }
    }

    private static func table(
        foreground: Int32 = shell, _ commands: (pid: Int32, group: Int32, command: String)...
    ) -> ProcessTable {
        ProcessTable(rows: [
            .init(pid: shell, parent: 1, group: shell, terminalGroup: foreground, command: "-zsh"),
        ] + commands.map {
            .init(pid: $0.pid, parent: shell, group: $0.group, terminalGroup: foreground, command: $0.command)
        })
    }

    @Test("a cold start is held past ten seconds, until the agent reports itself", arguments: [2, 10])
    func aColdStartIsHeld(every interval: Int) {
        let over = Self.ends(every: interval) {
            $0 < 40 ? .agent(hasReported: false, screen: ["loading \($0)"]) : .agent(hasReported: true, screen: [])
        }
        #expect(over == 40)
    }

    @Test("an agent that has drawn nothing yet is still starting", arguments: [[], ["", "   "]])
    func aBlankScreenIsHeld(screen: [String]) {
        let over = Self.ends { .agent(hasReported: $0 >= 40, screen: screen) }
        #expect(over == 40)
    }

    @Test("a shell still working before the agent appears is held")
    func aBusyShellIsHeld() {
        let over = Self.ends { $0 < 40 ? .working : .agent(hasReported: true, screen: []) }
        #expect(over == 40)
    }

    @Test("an agent whose screen stands still has started, whether it reports or not")
    func aStillScreenHasStarted() {
        let over = Self.ends { _ in .agent(hasReported: false, screen: ["Do you trust this folder?"]) }
        #expect(over == 6)
    }

    @Test("a screen that moves on starts the count of stillness again")
    func aMovingScreenIsHeld() {
        let over = Self.ends { .agent(hasReported: $0 >= 40, screen: ["step \($0 / 4)"]) }
        #expect(over == 40)
    }

    @Test("a closed pane ends it at once")
    func aClosedPaneEndsIt() {
        #expect(Self.ends { _ in .closed } == 0)
    }

    @Test("an agent that came and went ends it at once", arguments: [TerminalLaunchReading.quiet, .working])
    func anAgentThatLeftEndsIt(after: TerminalLaunchReading) {
        let over = Self.ends { $0 == 0 ? .agent(hasReported: false, screen: []) : after }
        #expect(over == 2)
    }

    @Test("a shell that stays quiet launched nothing", arguments: [(2, 8), (10, 10)])
    func aQuietShellGivesUp(every interval: Int, at expected: Int) {
        #expect(Self.ends(every: interval) { _ in .quiet } == expected)
    }

    @Test("work in the shell starts the count of quiet again")
    func workRestartsTheQuietCount() {
        let over = Self.ends { $0 == 6 ? .working : .quiet }
        #expect(over == 16)
    }

    @Test("a burst of readings is no more than the moment it took", arguments: [
        TerminalLaunchReading.quiet, .agent(hasReported: false, screen: ["a line"]),
    ])
    func aBurstCountsOnce(reading: TerminalLaunchReading) {
        var watch = TerminalLaunchWatch()
        let over = (0..<50).contains { watch.isOver(after: reading, at: Self.start + .milliseconds($0)) }
        #expect(!over)
    }

    @Test("a reading that arrives late says nothing, unless the pane has closed")
    func aLateReadingIsIgnored() {
        var watch = TerminalLaunchWatch()
        let seen = watch.isOver(after: .agent(hasReported: false, screen: []), at: Self.start + .seconds(2))
        let late = watch.isOver(after: .quiet, at: Self.start)
        let closed = watch.isOver(after: .closed, at: Self.start)
        #expect(!seen)
        #expect(!late)
        #expect(closed)
    }

    @Test("nothing the terminal does can hold it for ever", arguments: [2, 10])
    func nothingHoldsForEver(every interval: Int) {
        let restless: [(Int) -> TerminalLaunchReading] = [
            { _ in .unread },
            { _ in .working },
            { _ in .agent(hasReported: false, screen: []) },
            { .agent(hasReported: false, screen: ["\($0)"]) },
            { ($0 / interval).isMultiple(of: 2) ? .quiet : .working },
        ]
        for reading in restless {
            #expect(Self.ends(every: interval, reading: reading) == 120)
        }
    }

    @Test("the process table says what the pane is doing")
    func reads() {
        func read(
            _ shell: Int32?, _ table: ProcessTable?, isOpen: Bool = true, hasReported: Bool = false
        ) -> TerminalLaunchReading {
            .read(isOpen: isOpen, shell: shell, in: table, hasReported: hasReported, screen: ["a line"])
        }
        #expect(read(Self.shell, Self.table(), isOpen: false) == .closed)
        #expect(read(nil, nil, isOpen: false) == .closed)
        #expect(read(nil, Self.table()) == .unread)
        #expect(read(Self.shell, nil) == .unread)
        #expect(read(Self.shell, Self.table()) == .quiet)
        #expect(read(Self.shell, ProcessTable()) == .unread)
        #expect(read(Self.shell, Self.table(foreground: 101, (101, 101, "/bin/sh setup.sh"))) == .working)
        #expect(read(Self.shell, Self.table((101, Self.shell, "brew shellenv"))) == .working)
        #expect(read(Self.shell, Self.table((101, 101, "gitstatusd"))) == .quiet)
        #expect(
            read(Self.shell, Self.table(foreground: 101, (101, 101, "claude --session-id abc")), hasReported: true)
                == .agent(hasReported: true, screen: ["a line"])
        )
    }

    @Test("each workspace is settled by its own pane, and only once")
    func watchesAreSeparate() {
        let first = WorkspaceID.new()
        let second = WorkspaceID.new()
        var watches = TerminalLaunchWatches()
        watches.watch(first, launchedIn: "one")
        watches.watch(second, launchedIn: "two")

        let unread = watches.takeOver(after: ["three": .closed], at: Self.start)
        let over = watches.takeOver(after: ["one": .closed, "two": .working], at: Self.start)
        let again = watches.takeOver(after: ["one": .closed], at: Self.start)

        #expect(unread.isEmpty)
        #expect(over == [first])
        #expect(again.isEmpty)
        #expect(watches.panes == ["two"])
    }

    @Test("a pane keeps its count from one reading to the next")
    func watchesKeepCounting() {
        let id = WorkspaceID.new()
        var watches = TerminalLaunchWatches()
        watches.watch(id, launchedIn: "one")
        let first = watches.takeOver(after: ["one": .quiet], at: Self.start)
        let last = watches.takeOver(
            after: ["one": .quiet], at: Self.start + TerminalLaunchWatch.quietBeforeGivingUp
        )
        #expect(first.isEmpty)
        #expect(last == [id])
    }
}
