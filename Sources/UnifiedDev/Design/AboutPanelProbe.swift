import AppKit
import Core

#if DEBUG
@MainActor
enum AboutPanelProbe {
    private static let flag = "--about-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSApplication.shared.finishLaunching()
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-about")
    }

    private static var licences: URL? {
        ProbeHarness.value(for: "--licences").map { URL(filePath: $0) } ?? AboutWindow.licences
    }

    private static let identities: [(String, BuildIdentity)] = [
        ("release", .release(version: "1.3.2", build: "1.3.2")),
        ("development", .master(commit: "55c21ffa0000000")),
    ]

    private static func run() async {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        var failures: [String] = []
        for (name, identity) in identities {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: appearance)
                let scheme = appearance == .darkAqua ? "dark" : "light"
                failures += await shoot(identity, named: "\(name)-\(scheme)")
            }
        }
        for failure in failures {
            FileHandle.standardError.write(Data((failure + "\n").utf8))
        }
        FileHandle.standardError.write(Data("wrote to \(directory), \(failures.count) complaints\n".utf8))
        exit(failures.isEmpty ? 0 : 1)
    }

    private static func shoot(_ identity: BuildIdentity, named name: String) async -> [String] {
        NSApp.orderFrontStandardAboutPanel(
            options: AboutWindow.options(identity: identity, built: Date(), licences: licences)
        )
        guard let panel = NSApp.windows.first(where: \.isVisible),
              let frame = panel.contentView?.superview ?? panel.contentView else {
            return ["\(name): no About panel opened"]
        }
        panel.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        frame.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(400))
        frame.displayIfNeeded()
        var complaints = check(frame, for: identity, named: name)
        guard let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else {
            return complaints + ["\(name): nothing to draw into"]
        }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        panel.close()
        guard let drawn = bitmap.representation(using: .png, properties: [:]) else {
            return complaints + ["\(name): the drawing is not a png"]
        }
        do {
            try drawn.write(to: URL(filePath: directory + "/about-\(name).png"))
        } catch {
            complaints.append("\(name): \(error)")
        }
        return complaints
    }

    private static func said(in view: NSView) -> String {
        var found: [String] = []
        if let field = view as? NSTextField { found.append(field.stringValue) }
        if let text = view as? NSTextView { found.append(text.string) }
        return (found + view.subviews.map(said(in:))).joined(separator: "\n")
    }

    private static func linked(in view: NSView) -> Set<URL> {
        var found = Set<URL>()
        if let storage = (view as? NSTextView)?.textStorage {
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                if let url = value as? URL { found.insert(url) }
            }
        }
        return view.subviews.reduce(found) { $0.union(linked(in: $1)) }
    }

    private static func check(_ frame: NSView, for identity: BuildIdentity, named name: String) -> [String] {
        let said = said(in: frame)
        let thanked = licences.map(Acknowledgements.read(from:)) ?? []
        let version = AboutPanel.version(for: identity, built: Date())
        var wanted = [AboutPanel.name, version.application, version.build, AboutPanel.acknowledgementsTitle]
        wanted += AboutPanel.links(for: identity).map(\.title) + thanked.map(\.name)
        var complaints = wanted.filter { !$0.isEmpty && !said.contains($0) }.map { "\(name): the panel does not say \($0)" }
        let links = linked(in: frame)
        complaints += AboutPanel.links(for: identity).filter { !links.contains($0.url) }
            .map { "\(name): \($0.title) does not lead to \($0.url)" }
        complaints += links.filter { $0.absoluteString.contains("unified-dev-swift") }
            .map { "\(name): \($0) names the old repository" }
        if thanked.isEmpty { complaints.append("\(name): no package is thanked") }
        if thanked.contains(where: { $0.licence == nil }) {
            complaints.append("\(name): a package shipped without its licence")
        }
        return complaints
    }
}
#endif
