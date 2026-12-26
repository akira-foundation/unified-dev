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
    private static let layoutGrowthLimit = 3.0
    private static let allowance = 0.5
    private static let controlPairs = 20

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        NSApplication.shared.finishLaunching()
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static func run() async {
        let text = StreamMarkdownProbe.reply(characters: characters)
        let long = Stream(of: text, width: width, chunk: chunk)
        let short = Stream(of: text, width: width, chunk: chunk)
        let tenth = text.count / 10
        var samples: [Sample] = []
        while long.shown < tenth * 9 { samples.append(long.flush()) }
        while short.shown < tenth { _ = short.flush() }

        var passes = PairedTiming(), layouts = PairedTiming(), wholeParses = PairedTiming()
        while !long.isFinished {
            let shortFirst = passes.pairs.isMultiple(of: 2)
            let before = shortFirst ? short.flush() : nil
            let late = long.flush()
            let early = before ?? short.flush()
            samples.append(late)
            passes.add(early: early.pass, late: late.pass)
            layouts.add(early: early.layout, late: late.layout)
        }
        for _ in 0..<controlPairs { wholeParses.add(early: short.wholeParse(), late: long.wholeParse()) }

        let host = long.host
        let views = MarkdownSelectionProbe.textViews(in: host)
        let streamed = views.first?.textStorage?.string ?? ""
        let streamedHeight = views.first?.frame.height ?? 0
        let heights = shownAndMeasured(views.first)
        long.finish()
        let finished = MarkdownSelectionProbe.textViews(in: host).first
        let tenths = buckets(samples)
        let passHolds = passes.holds(limit: passGrowthLimit, allowance: allowance)
        let layoutHolds = layouts.holds(limit: layoutGrowthLimit, allowance: allowance)
        let growthIsSeen = wholeParses.growth > passGrowthLimit
        let matches = streamed == finished?.textStorage?.string && streamedHeight == finished?.frame.height
            && heights.shown == heights.measured && heights.shown == streamedHeight
        harness.write(.object([
            "passed": .bool(matches && views.count == 1 && layoutHolds && passHolds && growthIsSeen),
            "passGrowth": .number(passes.growth),
            "passPairs": .integer(passes.pairs),
            "layoutGrowth": .number(layouts.growth),
            "wholeParseGrowth": .number(wholeParses.growth),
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
        exit(0)
    }

    private static func shownAndMeasured(_ view: LinkTextView?) -> (shown: CGFloat, measured: CGFloat) {
        guard let view, let storage = view.textStorage, let layout = view.layoutManager,
              let container = view.textContainer, let overlay = view.markdown else { return (-1, -2) }
        layout.ensureLayout(for: container)
        let shown = ceil(layout.usedRect(for: container).height)
        return (shown, overlay.measuring.height(at: Double(container.containerSize.width), of: storage))
    }

    @MainActor
    private final class Stream {
        let host: NSHostingView<AnyView>
        private let text: String
        private let chunk: Int
        private let window: NSWindow
        private var cursor: String.Index
        private(set) var shown = 0

        init(of text: String, width: CGFloat, chunk: Int) {
            self.text = text
            self.chunk = max(1, chunk)
            cursor = text.startIndex
            let frame = NSRect(x: -9000, y: -9000, width: width, height: 900)
            window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            host = NSHostingView(rootView: Self.answer("", streaming: true))
            host.frame = NSRect(x: 0, y: 0, width: width, height: 900)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
        }

        var isFinished: Bool { cursor == text.endIndex }

        func flush() -> Sample {
            cursor = text.index(cursor, offsetBy: chunk, limitedBy: text.endIndex) ?? text.endIndex
            shown = text.distance(from: text.startIndex, to: cursor)
            host.rootView = Self.answer(String(text[..<cursor]), streaming: true)
            var sample = Sample(length: shown)
            MarkdownTextView.probeLayoutTap = { sample.layout += $0 * 1000 }
            MarkdownStreamSlot.probeTap = { _, _, seconds in sample.parse += seconds * 1000 }
            MarkdownStreamStages.tap = { stage, seconds in
                sample.stages[stage, default: 0] += seconds * 1000
                if stage == .hosts { sample.hostLayouts += 1 }
            }
            sample.pass = StreamLayoutProbe.milliseconds { host.layoutSubtreeIfNeeded() }
            MarkdownTextView.probeLayoutTap = nil
            MarkdownStreamSlot.probeTap = nil
            MarkdownStreamStages.tap = nil
            return sample
        }

        func wholeParse() -> Double {
            let written = String(text[..<cursor])
            return StreamLayoutProbe.milliseconds { _ = MarkdownParser.parse(written) }
        }

        func finish() {
            host.rootView = Self.answer(text, streaming: false)
            host.layoutSubtreeIfNeeded()
        }

        private static func answer(_ shown: String, streaming: Bool) -> AnyView {
            AnyView(MarkdownSelectionProbe.root(actions: TranscriptLinkActions(), text: shown, isStreaming: streaming))
        }
    }

    private static func milliseconds(of work: () -> Void) -> Double {
        let started = ProcessInfo.processInfo.systemUptime
        work()
        return (ProcessInfo.processInfo.systemUptime - started) * 1000
    }

    private struct Sample {
        var length: Int
        var layout = 0.0
        var parse = 0.0
        var pass = 0.0
        var stages: [MarkdownStreamStages.Stage: Double] = [:]
        var hostLayouts = 0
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
