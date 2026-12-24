import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum WorkSuggestionCardProbe {
    private static let flag = "--work-suggestion-card-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-work-suggestion-card")
    }

    private static let size = CGSize(width: 680, height: 460)

    private static let origin = Profile(
        id: ProfileID("orchard"), name: "Orchard", folder: "orchard", colour: "4C8DF6", symbol: "leaf"
    )
    private static let other = Profile(
        id: ProfileID("harbour"), name: "Harbour", folder: "harbour", colour: "E06C2A", symbol: "sailboat"
    )
    private static let choices = [origin, other]

    private struct Case {
        var name: String
        var target: WorkSuggestion.Target = .folder("/tmp/tidewater")
        var startedByAnAgent = false
        var destination: WorkSuggestionDestination?
    }

    private static func crossing(
        originIsOpen: Bool, destinationIsOpen: Bool, obstacle: WorkSuggestionReach.Obstacle? = nil, project: Repo? = nil
    ) -> WorkSuggestionDestination {
        WorkSuggestionDestination(
            profile: other, project: project, choices: project == nil ? choices : [],
            reach: WorkSuggestionReach(
                origin: origin, destination: other, originIsOpen: originIsOpen,
                destinationIsOpen: destinationIsOpen, obstacle: obstacle
            )
        )
    }

    private static var cases: [Case] {
        let almanac = WorkSuggestion.Target.project(RepoID("almanac"))
        let project = Repo(id: RepoID("almanac"), name: "almanac", path: "/tmp/almanac")
        return [
            Case(name: "agent-started", target: almanac, startedByAnAgent: true),
            Case(name: "owner-started", target: almanac),
            Case(name: "own-profile", destination: WorkSuggestionDestination(profile: origin, choices: choices)),
            Case(name: "linked", destination: crossing(originIsOpen: true, destinationIsOpen: true)),
            Case(name: "mode", destination: crossing(
                originIsOpen: true, destinationIsOpen: true, obstacle: .mode(.bypassPermissions)
            )),
            Case(name: "destination-closed", destination: crossing(originIsOpen: true, destinationIsOpen: false)),
            Case(name: "both-closed", destination: crossing(originIsOpen: false, destinationIsOpen: false)),
            Case(name: "already-project", target: almanac, destination: crossing(
                originIsOpen: true, destinationIsOpen: true, project: project
            )),
        ]
    }

    private static func suggestion(_ target: WorkSuggestion.Target) -> WorkSuggestion {
        WorkSuggestion(
            id: WorkSuggestionID("probe"), workspaceID: WorkspaceID("helper"), sessionID: SessionID("chat"),
            title: "Keep the last row of every import",
            why: "The importer in this workspace reads files the parser in the other project truncates.",
            prompt: "Make the parser keep the last row, with a test that fails without the fix.",
            target: target, createdAt: Date(timeIntervalSince1970: 1_750_000_000)
        )
    }

    private static func run() async {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            FileHandle.standardError.write(Data("\(directory): \(error)\n".utf8))
            exit(1)
        }
        var written = 0
        for scheme in [ColorScheme.light, .dark] {
            for drawing in cases {
                let context = WorkSuggestionCard.Context(
                    projectName: drawing.destination?.project == nil && drawing.destination != nil ? "tidewater" : "almanac",
                    workspaceName: "Helper", workspaceWasStartedByAnAgent: drawing.startedByAnAgent,
                    destination: drawing.destination
                )
                let card = WorkSuggestionCardBody(
                    suggestion: suggestion(drawing.target), context: context, isPressing: false, onPress: { _ in }, onOpenStarted: {}
                )
                .padding(Metrics.gutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Palette.surface)
                .environment(\.controlActiveState, .key)
                let file = "\(directory)/work-suggestion-\(drawing.name)-\(scheme == .dark ? "dark" : "light").png"
                guard let drawn = await OffscreenSnapshot.png(of: card, size: size, scheme: scheme, background: Palette.surface)
                else { continue }
                do {
                    try drawn.write(to: URL(filePath: file))
                    written += 1
                } catch {
                    FileHandle.standardError.write(Data("\(file): \(error)\n".utf8))
                }
            }
        }
        FileHandle.standardError.write(Data("wrote \(written) of \(cases.count * 2) to \(directory)\n".utf8))
        exit(written == cases.count * 2 ? 0 : 1)
    }
}
#endif
