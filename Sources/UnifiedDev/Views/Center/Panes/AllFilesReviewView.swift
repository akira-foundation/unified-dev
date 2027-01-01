import SwiftUI
import Core

struct AllFilesReviewView: View {
    let model: WorkspaceModel
    let selectedPath: String
    let navigationRevision: Int
    @State private var pendingDestination: String?
    @State private var landing = ReviewLanding()
    @State private var anchors = ReviewLandingAnchors()
    @State private var visibleRectCorrection: ReviewVisibleRectCorrection?
    @State private var settleTask: Task<Void, Never>?
    @State private var alignTask: Task<Void, Never>?
    @State private var layoutRevision = 0
    @State private var destinationPrepared = false
    @State private var collapsedPaths: Set<String> = []
    @State private var hasNavigated = false
    @State private var lastViewed: Set<String> = []

    var body: some View {
        if model.reviewFiles.isEmpty {
            EmptyStateView(
                glyph: "doc.text",
                title: "No changes",
                message: model.diffScope.emptyMessage(base: model.workspace.baseBranch)
            )
        } else {
            GeometryReader { geometry in
                ScrollViewReader { reader in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(model.reviewFiles) { file in
                                DiffView(
                                    model: model, file: file, embeddedWidth: geometry.size.width,
                                    defersDistantBlocks: true,
                                    isCollapsed: collapsedPaths.contains(file.path),
                                    onScrollFocus: {
                                        guard hasNavigated, pendingDestination == nil else { return }
                                        if model.selectedFilePath != file.path { model.selectedFilePath = file.path }
                                    },
                                    navigationTarget: pendingDestination == file.path,
                                    onNavigationLayout: {
                                        guard pendingDestination == file.path else { return }
                                        reportLanding("seen \(sight(of: file.path))")
                                        follow(file.path, using: reader)
                                    },
                                    onPrepared: {
                                        if pendingDestination == file.path, !destinationPrepared {
                                            destinationPrepared = true
                                            landing.reopen()
                                            reportLanding("prepared")
                                        }
                                        layoutRevision += 1
                                    },
                                    onToggleCollapsed: {
                                        pendingDestination = nil
                                        if !collapsedPaths.insert(file.path).inserted {
                                            collapsedPaths.remove(file.path)
                                        }
                                        reportFold()
                                    }
                                )
                                .id(file.path)
                            }
                        }
                        .coordinateSpace(.named(ReviewDocument.space))
                        .environment(\.reviewLandingAnchors, anchors)
                        .background {
                            ReviewNavigationInput(armed: pendingDestination != nil) {
                                pendingDestination = nil
                            }
                        }
                    }
                    .defaultScrollAnchor(.topLeading)
                    .publishesReviewVisibleRect(correctedTo: visibleRectCorrection)
                    .onScrollPhaseChange { _, phase in
                        if phase == .tracking || phase == .interacting || phase == .decelerating {
                            pendingDestination = nil
                        }
                    }
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        geometry.contentOffset.y <= geometry.contentInsets.top
                    } action: { _, atTop in
                        if hasNavigated, pendingDestination == nil, atTop, let path = model.reviewFiles.first?.path,
                           model.selectedFilePath != path {
                            model.selectedFilePath = path
                        }
                    }
                    .onChange(of: navigationRevision, initial: true) { _, _ in
                        let requested = hasNavigated ? selectedPath : model.selectedFilePath ?? selectedPath
                        hasNavigated = true
                        let path = requested.isEmpty ? model.reviewFiles.first?.path : requested
                        guard let path, model.reviewFiles.contains(where: { $0.path == path }) else { return }
                        collapsedPaths.remove(path)
                        destinationPrepared = false
                        landing.begin()
                        reportLanding("jump to \(path)")
                        pendingDestination = path
                        model.selectedFilePath = path
                        reader.scrollTo(path, anchor: .top)
                        restartSettleTimer(using: reader)
                    }
                    .onScrollGeometryChange(for: CGSize.self) { geometry in
                        geometry.contentSize
                    } action: { _, _ in
                        if let path = pendingDestination { follow(path, using: reader) }
                    }
                    .onChange(of: layoutRevision) { _, _ in
                        if let path = pendingDestination { follow(path, using: reader) }
                    }
                    .onChange(of: geometry.size.width) { _, _ in
                        guard let path = pendingDestination else { return }
                        destinationPrepared = false
                        landing.begin()
                        reportLanding("new width")
                        follow(path, using: reader)
                    }
                    .onChange(of: model.reviewFiles.map(\.path)) { _, paths in
                        collapsedPaths.formIntersection(paths)
                        if let pendingDestination, !paths.contains(pendingDestination) { self.pendingDestination = nil }
                    }
                    .onChange(of: viewedPaths, initial: true) { _, viewed in
                        guard let viewed else { return }
                        collapsedPaths = ReviewCollapse.collapsed(
                            collapsedPaths, viewed: viewed, wasViewed: lastViewed
                        )
                        lastViewed = viewed
                        reportFold()
                    }
                    .onDisappear {
                        settleTask?.cancel()
                        alignTask?.cancel()
                        landing.stopWatch()
                    }
                }
            }
        }
    }

    private var viewedPaths: Set<String>? {
        guard model.hasReadViewedFiles else { return nil }
        return Set(model.reviewFiles.filter { model.isViewed($0) }.map(\.path))
    }

    private func reportFold() {
        #if DEBUG
        ReviewFoldReport.report(collapsed: collapsedPaths)
        #endif
    }

    private func reportLanding(_ event: @autoclosure () -> String) {
        #if DEBUG
        ReviewLandingReport.report(event(), isSettled: landing.isSettled)
        #endif
    }

    private func follow(_ path: String, using reader: ScrollViewProxy) {
        guard !landing.isSettled else { return }
        let seen = sight(of: path)
        switch landing.follow(seen, isMeasured: anchors.isPresent(destination(in: path))) {
        case .ignore: break
        case .align: alignSoon(path)
        case .jump: scroll(to: path, using: reader)
        }
        if landing.needsWatch(after: seen) { restartSettleTimer(using: reader) }
    }

    private func alignSoon(_ path: String) {
        alignTask?.cancel()
        alignTask = Task {
            guard !Task.isCancelled, pendingDestination == path,
                  landing.follow(sight(of: path), isMeasured: true) == .align else { return }
            _ = anchors.align(destination(in: path))
        }
    }

    private func restartSettleTimer(using reader: ScrollViewProxy) {
        settleTask?.cancel()
        landing.startWatch()
        settleTask = Task {
            let missed = landing.missedPeriod
            try? await Task.sleep(for: missed)
            guard !Task.isCancelled, let path = pendingDestination else { return }
            redrawUndrawnBlocks()
            if sight(of: path) != .missed {
                landing.rest()
                try? await Task.sleep(for: ReviewLanding.quietPeriod - missed)
                guard !Task.isCancelled, pendingDestination == path else { return }
                redrawUndrawnBlocks()
            }
            await take(landing.quietPeriodElapsed(sight(of: path)), towards: path, using: reader)
        }
    }

    private func take(_ step: ReviewLanding.Step, towards path: String, using reader: ScrollViewProxy) async {
        switch step {
        case .settle:
            return reportLanding("settled after \(landing.retries) retries")
        case .wait:
            return restartSettleTimer(using: reader)
        case .jumpAgain, .startOver:
            reportLanding("retry \(landing.retries)")
        }
        if let definition = definitionID(in: path), anchors.align(.line(definition)) {
            return restartSettleTimer(using: reader)
        }
        landing.leave()
        leave(path, using: reader)
        if step == .startOver {
            try? await Task.sleep(for: .milliseconds(50))
        } else {
            await Task.yield()
        }
        guard !Task.isCancelled, pendingDestination == path else { return }
        scroll(to: path, using: reader)
        restartSettleTimer(using: reader)
    }

    private func redrawUndrawnBlocks() {
        guard let rect = anchors.rectOverUndrawnBlock else { return }
        visibleRectCorrection = ReviewVisibleRectCorrection(
            rect: rect, revision: (visibleRectCorrection?.revision ?? 0) + 1
        )
        reportLanding("blocks redrawn")
    }

    private func leave(_ path: String, using reader: ScrollViewProxy) {
        destinationPrepared = false
        if let detour = ReviewLanding.detour(from: path, in: model.reviewFiles.map(\.path)) {
            reader.scrollTo(detour, anchor: .top)
        }
    }

    private func reachableDefinition(in path: String) -> String? {
        guard let definition = definitionID(in: path) else { return nil }
        return destinationPrepared || anchors.isPresent(.line(definition)) ? definition : nil
    }

    private func sight(of path: String) -> ReviewLanding.Sight {
        #if DEBUG
        if landing.retries < ReviewLandingReport.forcedMisses { return .missed }
        #endif
        return anchors.sight(of: destination(in: path))
    }

    private func destination(in path: String) -> ReviewLandingAnchor.Kind {
        reachableDefinition(in: path).map { .line($0) } ?? .file(path)
    }

    private func definitionID(in path: String) -> String? {
        let absolute = (model.workspace.path as NSString).appendingPathComponent(path)
        return SourceEditorState.file(absolute).diffRequest.map { "\(path):definition:\($0.line)" }
    }

    private func scroll(to path: String, using reader: ScrollViewProxy) {
        if let definition = reachableDefinition(in: path) {
            reader.scrollTo(definition, anchor: .center)
        } else {
            reader.scrollTo(path, anchor: .top)
        }
    }
}
