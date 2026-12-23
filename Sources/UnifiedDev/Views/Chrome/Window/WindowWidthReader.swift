import AppKit
import Combine
import Core
import SwiftUI

struct WindowWidthReader: NSViewRepresentable {
    var floor: CGFloat
    var onChange: (WindowMeasure) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.floor = floor
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
        guard view.floor != floor else { return }
        view.floor = floor
        view.reportOnceTheWindowHasGrown()
    }

    final class ReaderView: NSView {
        private static let growth: Duration = .milliseconds(500)

        var floor: CGFloat = 0
        var onChange: ((WindowMeasure) -> Void)?
        private var resizes: AnyCancellable?
        private var reported: WindowMeasure?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            resizes = nil
            guard let window else { return }
            resizes = NotificationCenter.default
                .publisher(for: NSWindow.didResizeNotification, object: window)
                .sink { [weak self] _ in self?.reportSoon() }
            reportSoon()
        }

        func reportOnceTheWindowHasGrown() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.growth)
                self?.report()
            }
        }

        private func reportSoon() {
            Task { @MainActor [weak self] in self?.report() }
        }

        private func report() {
            guard let window else { return }
            let width = window.contentRect(forFrameRect: window.frame).width
            let measure = WindowMeasure(width: width, floor: floor)
            guard width > 0, measure != reported else { return }
            reported = measure
            onChange?(measure)
        }
    }
}
