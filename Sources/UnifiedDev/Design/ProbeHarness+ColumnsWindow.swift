import AppKit
import Core

#if DEBUG
extension ProbeHarness {
    func columnsWindow() async -> NSWindow {
        _ = await window()
        for attempt in 0..<120 {
            WelcomeWindow.close()
            if let found = NSApp.windows.first(where: { $0.contentView?.mainSplitView() != nil }) {
                if Self.isPresent("--window-hidden") { found.alphaValue = 0 }
                try? await Task.sleep(for: .seconds(1))
                return found
            }
            if attempt.isMultiple(of: 8) { Snapshot.nudgeTheMainWindowOpen() }
            try? await Task.sleep(for: .milliseconds(250))
        }
        let open = NSApp.windows.map { "\($0.identifier?.rawValue ?? "none")|\(type(of: $0))|visible=\($0.isVisible)" }
        fail("no window with columns opened, only \(open)")
    }
}
#endif
