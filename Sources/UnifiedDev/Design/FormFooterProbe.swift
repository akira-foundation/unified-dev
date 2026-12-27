import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum FormFooterProbe {
    private static let flag = "--form-footer-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-form-footer")
    }

    @Observable
    final class Notes {
        var shown: Shown

        init(_ shown: Shown) {
            self.shown = shown
        }
    }

    struct Shown {
        var failure: String?
        var refusal: String?
    }

    private enum Screen {
        case profileSheet
        case profileSheetEnd
        case projectAgents
        case conditionalFooters
        case runningColour
        case accountTwins
        case openPullRequests
    }

    private struct Scene {
        var name: String
        var screen: Screen
        var start: Shown
        var end: Shown?
    }

    private static let failure = "Could not save the account: database is locked"
    private static let refusal = ProfileDeletionRefused.hasProjects(count: 2).sentence
    private static let neither = Shown()
    private static let both = Shown(failure: failure, refusal: refusal)

    private static let akira = Profile(
        id: ProfileID("akira"), name: "Akira", folder: "akira", colour: Accent.all[2], symbol: "leaf"
    )

    private struct ProfileSheetScreen: View {
        let notes: Notes

        var body: some View {
            ProfileSheetBody(
                draft: .constant(ProfileDraft(editing: FormFooterProbe.akira, accounts: .own)),
                isNew: false,
                deletionRefusal: notes.shown.refusal,
                onDelete: {},
                onCancel: {},
                onSave: {}
            ) {
                AgentAccountRows(
                    options: AgentAccountProbe.twoAgentProfileOptions, failure: notes.shown.failure,
                    onPick: { _, _ in }, onAddAccount: nil
                )
                ProfileBridgeRows(isOn: .constant(true), isEnabled: true, failure: nil)
            }
        }
    }

    private struct ProjectAgentsScreen: View {
        let notes: Notes

        var body: some View {
            Form {
                AgentAccountRows(
                    options: AgentAccountProbe.profileOptions, failure: notes.shown.failure, onPick: { _, _ in }
                )
            }
            .settingsForm()
        }
    }

    private struct ConditionalFootersScreen: View {
        let notes: Notes

        var body: some View {
            Form {
                Section {
                    LabeledContent("Row one", value: "Value")
                    LabeledContent("Row two", value: "Value")
                } header: {
                    Text("First")
                } footer: {
                    if let failure = notes.shown.failure { Text(failure).settingsFootnote() }
                }
                Section {
                    LabeledContent("Row three", value: "Value")
                } header: {
                    Text("Second")
                } footer: {
                    if let refusal = notes.shown.refusal { Text(refusal).settingsFootnote() }
                }
                Section {
                    LabeledContent("Row four", value: "Value")
                } header: {
                    Text("Third")
                } footer: {
                    if let failure = notes.shown.failure { Text(failure).settingsFootnote() }
                }
            }
            .settingsForm()
        }
    }

    private static func run() async {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        var shots: [String: NSBitmapImageRep] = [:]
        var wanted = 0
        for scene in scenes {
            for scheme in [ColorScheme.light, .dark] {
                wanted += 1
                if let shot = await shoot(scene, scheme: scheme) { shots["\(scene.name)-\(scheme)"] = shot }
            }
        }
        FileHandle.standardError.write(Data("wrote \(shots.count) of \(wanted)\n".utf8))
        let report = FormFooterComparison.report(shots: shots, complete: shots.count == wanted)
        let path = directory + "/report.json"
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
              (try? data.write(to: URL(filePath: path))) != nil else { exit(1) }
        FileHandle.standardError.write(data + Data("\n".utf8))
        exit(report["passed"] as? Bool == true ? 0 : 1)
    }

    private static var scenes: [Scene] {
        [
            Scene(name: "control-none", screen: .conditionalFooters, start: neither),
            Scene(name: "control-all", screen: .conditionalFooters, start: both),
            Scene(name: "control-appear", screen: .conditionalFooters, start: neither, end: both),
            Scene(name: "control-clear", screen: .conditionalFooters, start: both, end: neither),
            Scene(name: "profile-none", screen: .profileSheet, start: neither),
            Scene(name: "profile-both", screen: .profileSheet, start: both),
            Scene(name: "profile-failure-only", screen: .profileSheet, start: Shown(failure: failure)),
            Scene(name: "profile-refusal-only", screen: .profileSheet, start: Shown(refusal: refusal)),
            Scene(name: "profile-appear", screen: .profileSheet, start: neither, end: both),
            Scene(name: "profile-clear", screen: .profileSheet, start: both, end: neither),
            Scene(name: "profile-end-none", screen: .profileSheetEnd, start: neither),
            Scene(name: "profile-end-both", screen: .profileSheetEnd, start: both),
            Scene(name: "profile-end-appear", screen: .profileSheetEnd, start: neither, end: both),
            Scene(name: "profile-end-clear", screen: .profileSheetEnd, start: both, end: neither),
            Scene(name: "project-none", screen: .projectAgents, start: neither),
            Scene(name: "project-failure", screen: .projectAgents, start: Shown(failure: failure)),
            Scene(name: "project-appear", screen: .projectAgents, start: neither, end: Shown(failure: failure)),
            Scene(name: "running-colour", screen: .runningColour, start: neither),
            Scene(name: "account-twins", screen: .accountTwins, start: neither),
            Scene(name: "open-pull-requests", screen: .openPullRequests, start: neither),
        ]
    }

    private static func view(_ screen: Screen, notes: Notes) -> AnyView {
        switch screen {
        case .profileSheet, .profileSheetEnd: AnyView(ProfileSheetScreen(notes: notes))
        case .projectAgents: AnyView(ProjectAgentsScreen(notes: notes))
        case .conditionalFooters: AnyView(ConditionalFootersScreen(notes: notes))
        case .runningColour: AnyView(RunningColourGallery())
        case .accountTwins: AnyView(AccountTwinsScreen())
        case .openPullRequests: AnyView(OpenPullRequestsScreen())
        }
    }

    private static func size(_ screen: Screen) -> CGSize {
        switch screen {
        case .profileSheet, .profileSheetEnd: CGSize(width: ProfileSheetMetrics.width, height: ProfileSheetMetrics.editHeight)
        case .projectAgents: CGSize(width: 620, height: 340)
        case .conditionalFooters: CGSize(width: 520, height: 520)
        case .runningColour: Gallery.runningColour.size
        case .accountTwins: AccountTwinsScreen.size
        case .openPullRequests: OpenPullRequestsScreen.size
        }
    }

    private static func shoot(_ scene: Scene, scheme: ColorScheme) async -> NSBitmapImageRep? {
        let canvas = size(scene.screen)
        let notes = Notes(scene.start)
        let host = NSHostingController(rootView: view(scene.screen, notes: notes)
            .frame(width: canvas.width, height: canvas.height)
            .background(Palette.surface)
            .transaction { $0.disablesAnimations = true }
            .environment(\.colorScheme, scheme))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: canvas), styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentViewController = host
        host.view.frame = CGRect(origin: .zero, size: canvas)
        host.view.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(400))
        host.view.displayIfNeeded()
        if let end = scene.end {
            notes.shown = end
            try? await Task.sleep(for: .milliseconds(800))
            host.view.layoutSubtreeIfNeeded()
            host.view.displayIfNeeded()
        }
        if scene.screen == .profileSheetEnd { await scrollToEnd(host.view) }
        guard let bitmap = host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds) else { return nil }
        host.view.cacheDisplay(in: host.view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]),
              (try? png.write(to: URL(filePath: "\(directory)/\(scene.name)-\(scheme).png"))) != nil else { return nil }
        withExtendedLifetime(window) {}
        return bitmap
    }

    private static func scrollToEnd(_ root: NSView) async {
        guard let scroll = ProbeHarness.transcriptScrollView(in: root) else { return }
        scroll.contentView.setBoundsOrigin(NSPoint(x: scroll.contentView.bounds.origin.x, y: scroll.endOffset))
        scroll.reflectScrolledClipView(scroll.contentView)
        try? await Task.sleep(for: .milliseconds(400))
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
    }
}
#endif
