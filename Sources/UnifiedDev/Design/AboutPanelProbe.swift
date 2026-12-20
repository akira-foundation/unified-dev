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

    private static var thanked: [Acknowledgement] {
        let licences = ProbeHarness.value(for: "--licences").map { URL(filePath: $0) } ?? AboutWindow.licences
        return licences.map(Acknowledgements.read(from:)) ?? []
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
        let thanked = thanked
        var failures: [String] = []
        if thanked.isEmpty { failures.append("no package is thanked") }
        if thanked.contains(where: { $0.licence == nil }) { failures.append("a package shipped without its licence") }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            NSApp.appearance = NSAppearance(named: appearance)
            let scheme = appearance == .darkAqua ? "dark" : "light"
            for (name, identity) in identities {
                failures += await shootAbout(identity, thanked: thanked, named: "\(name)-\(scheme)")
            }
            failures += await shootAcknowledgements(thanked: thanked, named: scheme)
        }
        for failure in failures {
            FileHandle.standardError.write(Data((failure + "\n").utf8))
        }
        FileHandle.standardError.write(Data("wrote to \(directory), \(failures.count) complaints\n".utf8))
        exit(failures.isEmpty ? 0 : 1)
    }

    private static func shootAbout(
        _ identity: BuildIdentity, thanked: [Acknowledgement], named name: String
    ) async -> [String] {
        NSApp.orderFrontStandardAboutPanel(options: AboutWindow.options(identity: identity, built: Date()))
        AboutCreditsLinks.attach()
        guard let panel = NSApp.windows.first(where: { $0.isVisible && $0 !== AcknowledgementsWindow.window }),
              let frame = panel.contentView?.superview ?? panel.contentView else {
            return ["\(name): no About panel opened"]
        }
        panel.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        frame.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(400))
        frame.displayIfNeeded()
        var complaints = checkAbout(frame, for: identity, thanked: thanked, named: name)
        complaints += photograph(frame, to: "about-\(name).png", named: name)
        panel.close()
        return complaints
    }

    private static func shootAcknowledgements(thanked: [Acknowledgement], named name: String) async -> [String] {
        let opened = await openAcknowledgementsFromAbout(named: name)
        guard opened.isEmpty, let window = AcknowledgementsWindow.window,
              let frame = window.contentView?.superview ?? window.contentView else {
            return opened.isEmpty ? ["\(name): the Acknowledgements window did not open"] : opened
        }
        window.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        frame.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(600))
        let said = await readAll(window)
        var complaints = checkAcknowledgements(said, thanked: thanked, named: name)
        frame.displayIfNeeded()
        complaints += photograph(frame, to: "acknowledgements-\(name).png", named: name)
        window.orderOut(nil)
        return complaints
    }

    private static func openAcknowledgementsFromAbout(named name: String) async -> [String] {
        NSApp.orderFrontStandardAboutPanel(
            options: AboutWindow.options(identity: identities[0].1, built: Date())
        )
        guard let credits = AboutCreditsLinks.attach() else {
            return ["\(name): the About panel has no Acknowledgements link to click"]
        }
        let panel = credits.window
        panel?.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        credits.clicked(onLink: AboutPanel.acknowledgementsLink, at: 0)
        try? await Task.sleep(for: .milliseconds(200))
        panel?.close()
        return AcknowledgementsWindow.window?.isVisible == true
            ? [] : ["\(name): clicking Acknowledgements in About opened nothing"]
    }

    private static func photograph(_ frame: NSView, to file: String, named name: String) -> [String] {
        guard let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else {
            return ["\(name): nothing to draw into"]
        }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        guard let drawn = bitmap.representation(using: .png, properties: [:]) else {
            return ["\(name): the drawing is not a png"]
        }
        do {
            try drawn.write(to: URL(filePath: directory + "/" + file))
        } catch {
            return ["\(name): \(error)"]
        }
        return []
    }

    private static func readAll(_ window: NSWindow) async -> [String] {
        guard let content = window.contentView else { return [] }
        var said = spoken(in: content)
        guard let scroll = scrollView(in: content), let document = scroll.documentView else { return said }
        var offset: CGFloat = 0
        for _ in 0..<400 {
            let step = max(scroll.contentView.bounds.height * 0.8, 40)
            guard offset + scroll.contentView.bounds.height < document.frame.height else { break }
            offset += step
            scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
            scroll.reflectScrolledClipView(scroll.contentView)
            content.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(60))
            said += spoken(in: content)
        }
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        content.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(300))
        return said
    }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }

    private static func spoken(in root: Any) -> [String] {
        guard let element = root as? any NSAccessibilityProtocol else { return [] }
        var found = [element.accessibilityLabel(), element.accessibilityValue() as? String, element.accessibilityTitle()]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        for child in element.accessibilityChildren() ?? [] {
            found += spoken(in: child)
        }
        return found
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

    private static func checkAbout(
        _ frame: NSView, for identity: BuildIdentity, thanked: [Acknowledgement], named name: String
    ) -> [String] {
        let said = said(in: frame)
        let version = AboutPanel.version(for: identity, built: Date())
        let wanted = [AboutPanel.name, version.application, version.build] + AboutPanel.links(for: identity).map(\.title)
        var complaints = wanted.filter { !$0.isEmpty && !said.contains($0) }.map { "\(name): the panel does not say \($0)" }
        complaints += thanked.filter { said.contains($0.name) }.map { "\(name): the panel still lists \($0.name)" }
        if said.contains("Permission is hereby granted") || said.contains("](") {
            complaints.append("\(name): the panel still carries licence text")
        }
        let links = linked(in: frame)
        complaints += AboutPanel.links(for: identity).filter { !links.contains($0.url) }
            .map { "\(name): \($0.title) does not lead to \($0.url)" }
        complaints += links.filter { $0.absoluteString.contains("unified-dev-swift") }
            .map { "\(name): \($0) names the old repository" }
        return complaints
    }

    private static func checkAcknowledgements(_ said: [String], thanked: [Acknowledgement], named name: String) -> [String] {
        guard !said.isEmpty else { return ["acknowledgements-\(name): the window says nothing that could be read"] }
        let text = said.joined(separator: "\n")
        let lines = text.components(separatedBy: .newlines)
        var complaints = thanked.filter { !text.contains($0.name) }
            .map { "acknowledgements-\(name): the window does not name \($0.name)" }
        complaints += thanked.compactMap(\.version).filter { !text.contains($0) }
            .map { "acknowledgements-\(name): the window does not show version \($0)" }
        let headings = thanked.flatMap(\.licenceBlocks).compactMap { block -> String? in
            if case .heading(_, let words) = block { words } else { nil }
        }
        complaints += headings.filter { !text.contains($0) }
            .map { "acknowledgements-\(name): the heading \($0) is missing" }
        complaints += lines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .map { "acknowledgements-\(name): a line starts with #: \($0.prefix(60))" }
        complaints += lines.filter { $0.contains("](") }
            .map { "acknowledgements-\(name): markdown link left in the text: \($0.prefix(60))" }
        return complaints
    }
}
#endif
