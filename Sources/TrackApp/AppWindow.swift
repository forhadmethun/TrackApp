import AppKit
import SwiftUI

/// A regular window for one SwiftUI view, created on first use and reused after closing.
@MainActor
final class AppWindow {
    private let title: String
    private let autosaveName: String
    private let resizableFrom: NSSize?
    private let content: () -> AnyView
    private var window: NSWindow?

    /// With `resizableFrom` the window opens at that size and can be resized. Otherwise it fits its content.
    init(_ title: String, autosaveName: String, resizableFrom: NSSize? = nil, content: @escaping () -> some View) {
        self.title = title
        self.autosaveName = autosaveName
        self.resizableFrom = resizableFrom
        self.content = { AnyView(content()) }
    }

    func show() {
        let window = window ?? make()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content()))
        window.title = title
        window.styleMask = resizableFrom != nil ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
        window.isReleasedWhenClosed = false
        if let resizableFrom { window.setContentSize(resizableFrom) }
        window.center()
        window.setFrameAutosaveName(autosaveName)
        return window
    }
}
