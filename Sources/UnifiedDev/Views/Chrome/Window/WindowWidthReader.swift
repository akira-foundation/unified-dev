import AppKit
import Combine
import SwiftUI

struct WindowWidthReader: NSViewRepresentable {
    var onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }

    final class ReaderView: NSView {
        var onChange: ((CGFloat) -> Void)?
        private var resizes: AnyCancellable?
        private var reported: CGFloat?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            resizes = nil
            guard let window else { return }
            resizes = NotificationCenter.default
                .publisher(for: NSWindow.didResizeNotification, object: window)
                .sink { [weak self] _ in self?.reportSoon() }
            reportSoon()
        }

        private func reportSoon() {
            Task { @MainActor [weak self] in self?.report() }
        }

        private func report() {
            guard let window else { return }
            let width = window.contentRect(forFrameRect: window.frame).width
            guard width > 0, width != reported else { return }
            reported = width
            onChange?(width)
        }
    }
}
