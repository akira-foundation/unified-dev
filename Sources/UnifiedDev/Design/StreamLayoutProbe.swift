import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum StreamLayoutProbe {
    private static let harness = ProbeHarness(subject: "stream-layout")

    static var isRequested: Bool { harness.isRequested }

    private static var characters: Int { ProbeHarness.count("--stream-layout-characters", or: 20_000) }
    private static var chunk: Int { ProbeHarness.count("--stream-layout-chunk", or: 20) }
    private static var width: CGFloat { ProbeHarness.points("--stream-layout-width", or: 560) }
    private static let passGrowthLimit = 1.5

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSApplication.shared.finishLaunching()
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static func run() async {
        let text = StreamMarkdownProbe.reply(characters: characters)
        let window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: width, height: 900),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        func answer(_ shown: String, streaming: Bool) -> AnyView {
            AnyView(MarkdownSelectionProbe.root(actions: TranscriptLinkActions(), text: shown, isStreaming: streaming))
        }
        let host = NSHostingView(rootView: answer("", streaming: true))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 900)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        var layoutSeconds = 0.0, parseSeconds = 0.0
        MarkdownTextView.probeLayoutTap = { layoutSeconds += $0 }
        MarkdownStreamSlot.probeTap = { _, _, seconds in parseSeconds += seconds }
        var stageSeconds: [MarkdownStreamStages.Stage: Double] = [:]
        var hostLayouts = 0
        MarkdownStreamStages.tap = { stage, seconds in
            stageSeconds[stage, default: 0] += seconds
            if stage == .hosts { hostLayouts += 1 }
        }
        var samples: [Sample] = []
        var cursor = text.startIndex
        while cursor < text.endIndex {
            cursor = text.index(cursor, offsetBy: max(1, chunk), limitedBy: text.endIndex) ?? text.endIndex
            host.rootView = answer(String(text[..<cursor]), streaming: true)
            layoutSeconds = 0
            parseSeconds = 0
            stageSeconds = [:]
            hostLayouts = 0
            let started = ProcessInfo.processInfo.systemUptime
            host.layoutSubtreeIfNeeded()
            let pass = ProcessInfo.processInfo.systemUptime - started
            samples.append(Sample(
                length: text.distance(from: text.startIndex, to: cursor),
                layout: layoutSeconds * 1000, parse: parseSeconds * 1000, pass: pass * 1000,
                stages: stageSeconds.mapValues { $0 * 1000 }, hostLayouts: hostLayouts
            ))
        }
        MarkdownTextView.probeLayoutTap = nil
        MarkdownStreamSlot.probeTap = nil
        MarkdownStreamStages.tap = nil

        let views = MarkdownSelectionProbe.textViews(in: host)
        let streamed = views.first?.textStorage?.string ?? ""
        let streamedHeight = views.first?.frame.height ?? 0
        let heights = shownAndMeasured(views.first)
        host.rootView = answer(text, streaming: false)
        host.layoutSubtreeIfNeeded()
        let finished = MarkdownSelectionProbe.textViews(in: host).first
        let tenths = buckets(samples)
        let first = tenths.first?.layout ?? 0, last = tenths.last?.layout ?? 0
        let passStart = tenths.prefix(2).map(\.passMedian).min() ?? 0, passEnd = tenths.last?.passMedian ?? 0
        let passHolds = passEnd <= passStart * passGrowthLimit + 0.5
        let matches = streamed == finished?.textStorage?.string && streamedHeight == finished?.frame.height
            && heights.shown == heights.measured && heights.shown == streamedHeight
        harness.write(.object([
            "passed": .bool(matches && views.count == 1 && last <= first * 3 + 0.5 && passHolds),
            "passGrowth": .number(passStart > 0 ? passEnd / passStart : 0),
            "passGrowthLimit": .number(passGrowthLimit),
            "characters": .integer(text.count),
            "flushes": .integer(samples.count),
            "chunkCharacters": .integer(chunk),
            "windowWidth": .number(Double(width)),
            "textWidth": .number(Double(views.first?.frame.width ?? 0)),
            "shownLayoutHeight": .number(Double(heights.shown)),
            "measuredLayoutHeight": .number(Double(heights.measured)),
            "textViews": .integer(views.count),
            "streamedMatchesFinished": .bool(matches),
            "streamedHeight": .number(Double(streamedHeight)),
            "finishedHeight": .number(Double(finished?.frame.height ?? 0)),
            "layoutMsTotal": .number(samples.reduce(0) { $0 + $1.layout }),
            "passMsTotal": .number(samples.reduce(0) { $0 + $1.pass }),
            "parseMsTotal": .number(samples.reduce(0) { $0 + $1.parse }),
            "byLength": .array(tenths.map(\.report)),
        ]), echo: true)
        window.close()
        exit(0)
    }

    private static func shownAndMeasured(_ view: LinkTextView?) -> (shown: CGFloat, measured: CGFloat) {
        guard let view, let storage = view.textStorage, let layout = view.layoutManager,
              let container = view.textContainer, let overlay = view.markdown else { return (-1, -2) }
        layout.ensureLayout(for: container)
        let shown = ceil(layout.usedRect(for: container).height)
        return (shown, overlay.measuring.height(at: Double(container.containerSize.width), of: storage))
    }

    private struct Sample {
        var length: Int
        var layout: Double
        var parse: Double
        var pass: Double
        var stages: [MarkdownStreamStages.Stage: Double]
        var hostLayouts: Int
    }

    private struct Bucket {
        var upTo: Int
        var layout: Double
        var parse: Double
        var pass: Double
        var passMedian: Double
        var stages: [MarkdownStreamStages.Stage: Double]
        var hostLayouts: Double

        var report: JSONValue {
            .object([
                "upToCharacters": .integer(upTo),
                "layoutMsPerFlush": .number(layout),
                "parseMsPerFlush": .number(parse),
                "passMsPerFlush": .number(pass),
                "passMedianMs": .number(passMedian),
                "hostLayoutsPerFlush": .number(hostLayouts),
                "stageMsPerFlush": .object(Dictionary(uniqueKeysWithValues: stages.map { ($0.key.rawValue, JSONValue.number($0.value)) })),
            ])
        }
    }

    private static func buckets(_ samples: [Sample]) -> [Bucket] {
        let size = max(1, (samples.count + 9) / 10)
        return stride(from: 0, to: samples.count, by: size).map { start in
            let slice = samples[start..<min(samples.count, start + size)]
            let count = Double(slice.count)
            return Bucket(
                upTo: slice.last?.length ?? 0,
                layout: slice.reduce(0) { $0 + $1.layout } / count,
                parse: slice.reduce(0) { $0 + $1.parse } / count,
                pass: slice.reduce(0) { $0 + $1.pass } / count,
                passMedian: slice.map(\.pass).sorted()[slice.count / 2],
                stages: Dictionary(uniqueKeysWithValues: MarkdownStreamStages.Stage.allCases.map { stage in
                    (stage, slice.reduce(0) { $0 + ($1.stages[stage] ?? 0) } / count)
                }),
                hostLayouts: Double(slice.reduce(0) { $0 + $1.hostLayouts }) / count
            )
        }
    }
}
#endif
