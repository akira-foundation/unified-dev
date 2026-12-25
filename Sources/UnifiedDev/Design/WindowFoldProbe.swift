import AppKit
import Core

#if DEBUG
@MainActor
enum WindowFoldProbe {
    static let harness = ProbeHarness(subject: "window-fold")
    static var isRequested: Bool { harness.isRequested }
    static func schedule() { Task { @MainActor in await run() } }

    private static let blankInk = 0.002
    private static let roomy: CGFloat = 1_300
    private static let squeezed: CGFloat = 560

    private struct Look {
        var width: CGFloat
        var floor: CGFloat
        var filled: CGFloat
        var columns: [ArchivedColumnsProbe.Drawn.Column]
        var ownerHidSidebar: Bool

        @MainActor
        init(_ window: NSWindow, app: AppModel) {
            window.layoutIfNeeded()
            width = window.contentRect(forFrameRect: window.frame).width
            floor = window.contentMinSize.width
            filled = window.contentView?.mainSplitView()?.frame.width ?? 0
            columns = ArchivedColumnsProbe.measure(window).columns
            ownerHidSidebar = app.isSidebarHidden
        }

        var drawsSidebar: Bool { columns.first?.onScreen == true }
        var drawsCentre: Bool { columns.count == 3 && columns[1].onScreen }
        var drawsInspector: Bool { columns.count == 3 && columns[2].onScreen }

        var json: JSONValue {
            .object([
                "width": .number(Double(width)),
                "floor": .number(Double(floor)),
                "filled": .number(Double(filled)),
                "ownerHidSidebar": .bool(ownerHidSidebar),
                "columns": .array(columns.map {
                    .object([
                        "onScreen": .bool($0.onScreen), "width": .number(Double($0.width)), "ink": .number($0.ink),
                    ])
                }),
            ])
        }
    }

    private static func run() async {
        guard Bundle.main.bundleIdentifier?.hasSuffix(".window-fold-probe") == true else {
            harness.fail("runs only in the bundle Tools/window-fold-probe.sh makes")
        }
        guard ProcessInfo.processInfo.environment["UD_DB_PATH"]?.isEmpty == false else {
            harness.fail("runs only against a database of its own, named in UD_DB_PATH")
        }
        let window = await harness.columnsWindow()
        guard let app = ProbeHarness.appModel, let store = app.store else { harness.fail("no app store") }
        for _ in 0..<200 where !app.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }

        var failures: [String] = []
        var report: [String: JSONValue] = [:]
        let withSidebar = UnifiedDevApp.widths.minimum(withInspector: false, hidesSidebar: false)
        let withoutSidebar = UnifiedDevApp.widths.minimum(withInspector: false, hidesSidebar: true)
        let everything = UnifiedDevApp.widths.minimum(withInspector: true, hidesSidebar: false)
        let inspectorAlone = UnifiedDevApp.widths.minimum(withInspector: true, hidesSidebar: true)

        func pause() async { try? await Task.sleep(for: .milliseconds(600)) }

        func resize(to width: CGFloat) { Self.resize(window, to: width) }

        func look(_ name: String) async -> Look {
            try? await Task.sleep(for: .milliseconds(900))
            let look = Look(window, app: app)
            report[name] = look.json
            harness.photograph(window, named: name)
            if !look.drawsCentre { failures.append("\(name): the centre column is not drawn") }
            if abs(look.filled - look.width) > 1 {
                failures.append("\(name): the columns are \(look.filled) wide in a window of \(look.width)")
            }
            if look.drawsCentre, look.columns[1].ink < blankInk {
                failures.append("\(name): the centre column is blank, ink \(look.columns[1].ink)")
            }
            return look
        }

        func check(_ holds: Bool, _ message: String) {
            if !holds { failures.append(message) }
        }

        func toggleSidebar() {
            NotificationCenter.default.post(name: .unifieddevToggleSidebar, object: nil)
        }

        var split: NSSplitViewController? {
            window.contentView?.mainSplitView()?.delegate as? NSSplitViewController
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("unifieddev-window-fold-\(UUID().uuidString)")
        let live: Workspace
        do {
            live = try await makeWorkspace(at: root, app: app, store: store)
        } catch {
            harness.fail("the fixture could not be built: \(error)")
        }

        app.isInspectorVisible = false
        app.selection = .workspace(live.id)
        await pause()

        resize(to: withSidebar)
        let shown = await look("01-shown-at-its-floor")
        check(shown.drawsSidebar, "a window at its floor folded a sidebar it has room for")
        check(abs(shown.floor - withSidebar) < 1, "with the sidebar shown the floor is \(shown.floor), wanted \(withSidebar)")

        toggleSidebar()
        await pause()
        resize(to: withoutSidebar)
        for (name, appearance) in [
            ("02-hidden-at-its-floor-light", NSAppearance.Name.aqua), ("02-hidden-at-its-floor-dark", .darkAqua),
        ] {
            window.appearance = NSAppearance(named: appearance)
            let hidden = await look(name)
            check(!hidden.drawsSidebar, "\(name): the hidden sidebar is drawn")
            check(abs(hidden.floor - withoutSidebar) < 1, "\(name): the floor is \(hidden.floor), wanted \(withoutSidebar)")
            check(abs(hidden.width - withoutSidebar) < 1, "\(name): the window is \(hidden.width) wide, wanted \(withoutSidebar)")
        }
        window.appearance = nil

        toggleSidebar()
        let back = await look("03-shown-again")
        check(back.drawsSidebar, "asking for the sidebar in a narrow window did not bring it back")
        check(!back.ownerHidSidebar, "the sidebar came back and is still recorded as hidden")
        check(back.width >= withSidebar - 1, "the window did not grow for the sidebar: \(back.width)")

        toggleSidebar()
        await pause()
        resize(to: withoutSidebar)
        await pause()
        check(pressSidebarButton(in: window), "the toolbar has no sidebar button")
        let native = await look("04-shown-by-the-toolbar-button")
        check(native.drawsSidebar, "the toolbar's button did not bring the sidebar back")
        check(!native.ownerHidSidebar, "the toolbar's button was not taken as the owner's")

        resize(to: withSidebar)
        await pause()
        split?.splitView.setPosition(380, ofDividerAt: 0)
        await pause()
        let dragged = Look(window, app: app).columns.first?.width ?? 0
        app.isInspectorVisible = true
        var foldedSamples = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(10))
            if split?.splitViewItems.first?.isCollapsed != false { foldedSamples += 1 }
        }
        report["foldedWhileTheInspectorOpened"] = .integer(foldedSamples)
        let inspecting = await look("05-inspector-opened")
        check(inspecting.drawsSidebar && inspecting.drawsInspector, "opening the inspector did not leave all three columns")
        check(foldedSamples == 0, "opening the inspector folded the sidebar for \(foldedSamples) of 60 samples")
        check(dragged > 300, "the sidebar could not be dragged wide, it is \(dragged)")
        check(
            (inspecting.columns.first?.width ?? 0) >= dragged - 1,
            "opening the inspector narrowed the sidebar from \(dragged) to \(inspecting.columns.first?.width ?? 0)"
        )
        check(!inspecting.ownerHidSidebar, "opening the inspector was recorded as the owner hiding the sidebar")
        check(inspecting.width >= everything - 1, "the window did not grow for the inspector: \(inspecting.width)")

        toggleSidebar()
        await pause()
        resize(to: inspectorAlone)
        let alone = await look("06-inspector-without-sidebar")
        check(!alone.drawsSidebar && alone.drawsInspector, "the inspector's floor drew the wrong columns")
        check(abs(alone.width - inspectorAlone) < 1, "with no sidebar the window is \(alone.width), wanted \(inspectorAlone)")
        toggleSidebar()
        app.isInspectorVisible = false
        await pause()

        window.contentMinSize.width = 0
        resize(to: squeezed)
        let forced = await look("07-forced-under-its-floor")
        let fits = UnifiedDevApp.widths.sidebarMaximum(sharing: forced.width, withInspector: false) != nil
        report["reachedTheFold"] = .bool(!fits)
        check(forced.drawsSidebar == fits, "at \(forced.width) the sidebar drawn is \(forced.drawsSidebar), wanted \(fits)")
        check(!forced.ownerHidSidebar, "a sidebar folded for width was recorded as hidden by the owner")

        toggleSidebar()
        await pause()
        check(app.isSidebarHidden, "a sidebar folded for width could not be hidden")
        toggleSidebar()
        await pause()
        check(!app.isSidebarHidden, "a sidebar folded for width could not be asked for again")

        resize(to: roomy)
        let restored = await look("08-widened-again")
        check(restored.drawsSidebar, "a sidebar folded for width did not come back with the room")
        check(!restored.ownerHidSidebar, "widening recorded the sidebar as hidden by the owner")

        do {
            guard let repo = app.repos.first else { harness.fail("the fixture project is gone") }
            let terminal = try await app.startWorkspace(
                in: repo, prompt: "", opensWith: .terminal, select: true, name: "Lighthouse"
            )
            try? await Task.sleep(for: .seconds(2))
            let ordered = await checkOrders(
                window: window, app: app, showing: [("terminal", terminal.id), ("chat", live.id)]
            )
            report["orders"] = ordered.report
            failures += ordered.failures
            await TerminalSessionStore.shared.discard(workspaceID: terminal.id)
        } catch {
            failures.append("the terminal workspace could not be started: \(error)")
        }

        try? FileManager.default.removeItem(at: root)
        report["passed"] = .bool(failures.isEmpty)
        report["failures"] = .strings(failures)
        harness.write(.object(report), echo: true)
        exit(failures.isEmpty ? 0 : 1)
    }

    private static func pressSidebarButton(in window: NSWindow) -> Bool {
        let button = window.toolbar?.items.first { $0.itemIdentifier.rawValue.hasSuffix("navigationSplitView.toggleSidebar") }
        guard let view = button?.view, view.window === window else { return false }
        let place = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )
        }
        guard let down = event(.leftMouseDown), let up = event(.leftMouseUp) else { return false }
        window.postEvent(up, atStart: false)
        window.sendEvent(down)
        return true
    }

    private static func makeWorkspace(at root: URL, app: AppModel, store: Store) async throws -> Workspace {
        let path = root.appendingPathComponent("atlas").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q", "-b", "main"], cwd: path)
        try await Shell.check(
            "git", ArchivedColumnsProbe.author + ["commit", "--allow-empty", "-qm", "Draw the first map"], cwd: path
        )
        let repo = try await store.upsert(Repo(name: "Atlas", path: path))
        let live = try await ArchivedColumnsProbe.worktree("Dinghy", branch: "dinghy", in: repo, at: root, store: store)
        _ = try await store.upsert(Session(workspaceID: live.id, title: "Only chat"))
        await app.reload()
        return live
    }
}
#endif
