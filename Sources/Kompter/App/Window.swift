import AppKit
import SwiftUI

@Observable
final class WindowState {
    static let shared = WindowState()
    var isKey = true
    var isFullScreen = false
    var isZoomed = false
}

final class ChromeWindow: NSWindow {
    static let margin: CGFloat = 14
    private var restoreFrame: NSRect?

    init<V: View>(root: V) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1340, height: 880),
                   styleMask: [.borderless, .resizable, .miniaturizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenPrimary, .managed]
        minSize = NSSize(width: 980, height: 640)
        animationBehavior = .documentWindow
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.backgroundColor = .clear
        contentView = host
        setFrameAutosaveName("KompterMain")
        if !setFrameUsingName("KompterMain") { center() }

        let nc = NotificationCenter.default
        nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: self, queue: .main) { _ in WindowState.shared.isKey = true }
        nc.addObserver(forName: NSWindow.didResignKeyNotification, object: self, queue: .main) { _ in WindowState.shared.isKey = false }
        nc.addObserver(forName: NSWindow.didResizeNotification, object: self, queue: .main) { [weak self] _ in self?.invalidateShadow() }
        nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: self, queue: .main) { _ in WindowState.shared.isFullScreen = true }
        nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main) { _ in WindowState.shared.isFullScreen = false }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func toggleZoom() {
        guard let screen = screen ?? NSScreen.main else { return }
        let target = screen.visibleFrame.insetBy(dx: -Self.margin + 4, dy: -Self.margin + 4)
        if let restoreFrame, WindowState.shared.isZoomed {
            setFrame(restoreFrame, display: true, animate: true)
            self.restoreFrame = nil
            WindowState.shared.isZoomed = false
        } else {
            restoreFrame = frame
            setFrame(target, display: true, animate: true)
            WindowState.shared.isZoomed = true
        }
    }

    override func performClose(_ sender: Any?) { close() }
    override func performMiniaturize(_ sender: Any?) { miniaturize(sender) }
    override func performZoom(_ sender: Any?) { toggleZoom() }
}

struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                (window as? ChromeWindow)?.toggleZoom()
            } else {
                window?.performDrag(with: event)
            }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
