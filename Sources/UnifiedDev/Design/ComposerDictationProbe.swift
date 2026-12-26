import AppKit
import Core
import ScreenCaptureKit
import SwiftUI

#if DEBUG
@MainActor
enum ComposerDictationProbe {
    private static let flag = "--composer-dictation-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        Snapshot.refuseWithoutDatabase(flag: flag)
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSApplication.shared.finishLaunching()
        ProbeHarness.buildAccessibilityTree()
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-composer-dictation")
    }

    private enum Composer: String, CaseIterable {
        case chat
        case newWorkspace = "new-workspace"
        case withoutAgentControls = "without-agent-controls"

        var intent: ComposerIntent { self == .newWorkspace ? .create : .send }
    }

    private struct Scene {
        var composer: Composer
        var width: CGFloat
        var isListening: Bool
        var scheme: ColorScheme

        var name: String {
            "\(composer.rawValue)-\(Int(width))-\(isListening ? "listening" : "resting")-\(scheme)"
        }
    }

    private struct Element {
        var label: String
        var value: String?
        var frame: CGRect
    }

    private static let widths = [Metrics.centreColumnMinimum, 760]
    private static let height: CGFloat = 80
    private static let glyphReach: CGFloat = 12

    private static func run() async {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        let app = AppModel()
        var complaints: [String] = []
        for composer in Composer.allCases {
            for width in widths {
                for scheme in [ColorScheme.light, .dark] {
                    var glyphs: [PixelGrid] = []
                    for isListening in [false, true] {
                        let scene = Scene(composer: composer, width: width, isListening: isListening, scheme: scheme)
                        let drawn = await shoot(scene, app: app)
                        complaints += drawn.complaints
                        if let glyph = drawn.glyph { glyphs.append(glyph) }
                    }
                    if glyphs.count == 2, PixelDifference.isSame(glyphs[0], glyphs[1]) {
                        complaints.append("\(composer.rawValue)-\(Int(width))-\(scheme): listening looks like resting")
                    }
                }
            }
        }
        for complaint in complaints { FileHandle.standardError.write(Data((complaint + "\n").utf8)) }
        FileHandle.standardError.write(Data("wrote to \(directory), \(complaints.count) complaints\n".utf8))
        exit(complaints.isEmpty ? 0 : 1)
    }

    private static func footer(_ scene: Scene) -> some View {
        ComposerFooterView(
            controls: ComposerControls(),
            onChange: { _ in },
            context: scene.composer == .chat ? ContextWindowUsage(used: 60_000, limit: 200_000) : nil,
            isRunning: scene.composer == .chat,
            canSend: true,
            intent: scene.composer.intent,
            onAttach: {},
            dictation: ComposerDictationControl(
                isListening: scene.isListening, failure: nil, onToggle: {}, onDismissFailure: {}
            ),
            onQuickPrompt: { _ in },
            onSend: {},
            onSideConversation: scene.composer == .chat ? {} : nil,
            showsAgentControls: scene.composer != .withoutAgentControls,
            usesCLIChat: scene.composer == .newWorkspace ? .constant(false) : nil,
            settingsCloseRequests: ComposerSettingsCloseRequests()
        )
    }

    private static func shoot(_ scene: Scene, app: AppModel) async -> (complaints: [String], glyph: PixelGrid?) {
        let canvas = CGSize(width: scene.width, height: height)
        let host = NSHostingController(rootView: footer(scene)
            .composerBox(isFocused: .constant(false), isFloating: true)
            .padding(.horizontal, ComposerLayout.horizontalInset)
            .frame(width: canvas.width, height: canvas.height)
            .background(Palette.surface)
            .transaction { $0.disablesAnimations = true }
            .environment(\.colorScheme, scene.scheme)
            .environment(app))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: GalleryOffscreen.parked, size: canvas),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scene.scheme == .dark ? .darkAqua : .aqua)
        window.contentViewController = host
        window.setContentSize(canvas)
        window.orderFrontRegardless()
        GalleryOffscreen.park(window)
        defer { window.close() }
        try? await Task.sleep(for: .milliseconds(600))
        host.view.layoutSubtreeIfNeeded()
        host.view.displayIfNeeded()

        let shown = elements(in: host.view, of: window).sorted { $0.frame.minX < $1.frame.minX }
        var complaints = check(shown, scene: scene)
        if await !photograph(host.view, in: window, named: scene.name) { complaints.append("was not photographed") }
        let button = shown.first { $0.label == ComposerDictationButton.label }
        return (complaints.map { "\(scene.name): \($0)" }, button.flatMap { glyph(at: $0.frame, in: host.view) })
    }

    private static func check(_ shown: [Element], scene: Scene) -> [String] {
        guard let place = shown.firstIndex(where: { $0.label == ComposerDictationButton.label }) else {
            return ["there is no microphone, only \(shown.map(\.label))"]
        }
        var complaints: [String] = []
        let wanted = scene.isListening ? "Listening" : "Off"
        if shown[place].value != wanted {
            complaints.append("the microphone says \(shown[place].value ?? "nothing") and not \(wanted)")
        }
        let after = shown[(place + 1)...]
        if after.count != 1 || after.first?.label.hasPrefix(scene.composer.intent.title) != true {
            complaints.append("after the microphone comes \(after.map(\.label)) and not the send button alone")
        }
        let inset = ComposerLayout.horizontalInset + Metrics.gutter
        let room = inset...(scene.width - inset)
        complaints += shown.filter { !room.contains($0.frame.minX.rounded()) || !room.contains($0.frame.maxX.rounded()) }
            .map { "\($0.label) at \($0.frame.minX)...\($0.frame.maxX) leaves \(room)" }
        complaints += zip(shown, shown.dropFirst()).filter { $0.frame.maxX > $1.frame.minX + 1 }
            .map { "\($0.label) runs into \($1.label)" }
        return complaints
    }

    private static func elements(in root: Any, of window: NSWindow) -> [Element] {
        guard let node = root as? NSObject else { return [] }
        if let label = read("accessibilityLabel", of: node) as? String, !label.isEmpty,
           let frame = (read("accessibilityFrame", of: node) as? NSValue)?.rectValue {
            return [Element(
                label: label, value: read("accessibilityValue", of: node) as? String,
                frame: window.convertFromScreen(frame)
            )]
        }
        let children = read("accessibilityChildren", of: node) as? [Any] ?? []
        return children.flatMap { elements(in: $0, of: window) }
    }

    private static func read(_ attribute: String, of node: NSObject) -> Any? {
        node.responds(to: NSSelectorFromString(attribute)) ? node.value(forKey: attribute) : nil
    }

    private static func glyph(at button: CGRect, in view: NSView) -> PixelGrid? {
        let centre = view.convert(CGPoint(x: button.midX, y: button.midY), from: nil)
        let square = CGRect(
            x: centre.x.rounded() - glyphReach, y: centre.y.rounded() - glyphReach,
            width: glyphReach * 2, height: glyphReach * 2
        )
        return drawing(of: square, in: view).map(PixelGrid.init)
    }

    private static func drawing(of rect: CGRect, in view: NSView) -> NSBitmapImageRep? {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: bitmap)
        return bitmap
    }

    private static func photograph(_ view: NSView, in window: NSWindow, named name: String) async -> Bool {
        let captured = await captured(window)
        let bitmap = captured.map(NSBitmapImageRep.init(cgImage:)) ?? drawing(of: view.bounds, in: view)
        guard let png = bitmap?.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(filePath: "\(directory)/\(name).png"))) != nil
    }

    private static func captured(_ window: NSWindow) async -> CGImage? {
        do {
            guard let target = try await WindowCapture.own(window) else { return nil }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(window.frame.width) * 2
            configuration.height = Int(window.frame.height) * 2
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            return try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: target), configuration: configuration
            )
        } catch {
            FileHandle.standardError.write(Data("photographed without the glass: \(error)\n".utf8))
            return nil
        }
    }
}
#endif
