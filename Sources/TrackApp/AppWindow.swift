import AppKit
import SwiftUI

/// A regular window for one SwiftUI view, created on first use and reused after closing.
@MainActor
final class AppWindow {
    private let title: String
    private let autosaveName: String
    private let isResizable: Bool
    private let content: () -> AnyView
    private var window: NSWindow?

    init(_ title: String, autosaveName: String, isResizable: Bool = false, content: @escaping () -> some View) {
        self.title = title
        self.autosaveName = autosaveName
        self.isResizable = isResizable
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
        window.styleMask = isResizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName(autosaveName)
        return window
    }
}
