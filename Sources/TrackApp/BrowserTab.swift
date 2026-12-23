import AppKit

/// Asks the browser in front for the address of its open tab.
@MainActor
final class BrowserTab: ObservableObject {
    struct Browser: Identifiable {
        let id: String
        let name: String
        /// False when the browser gives no way to tell, so private windows are recorded too.
        var hidesPrivateWindows = true
    }

    nonisolated static let browsers = [
        Browser(id: "com.apple.Safari", name: "Safari", hidesPrivateWindows: false),
        Browser(id: "com.google.Chrome", name: "Google Chrome"),
        Browser(id: "company.thebrowser.Browser", name: "Arc"),
        Browser(id: "com.brave.Browser", name: "Brave"),
        Browser(id: "company.thebrowser.dia", name: "Dia", hidesPrivateWindows: false),
        Browser(id: "com.microsoft.edgemac", name: "Microsoft Edge"),
        Browser(id: "com.vivaldi.Vivaldi", name: "Vivaldi"),
    ]

    /// Browsers the user turned on.
    @Published var enabled: Set<String> { didSet { defaults.set(Array(enabled), forKey: "websiteBrowsers") } }
    /// Browsers macOS doesn't let TrackApp ask.
    @Published private(set) var refused: Set<String> = []

    private let defaults: UserDefaults
    private var state = Polling()
    /// A hanging script can't be stopped, so there is one at a time, away from the main thread.
    private let queue = DispatchQueue(label: "com.tuum.trackapp.browser-tab")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = Set(defaults.stringArray(forKey: "websiteBrowsers") ?? [])
    }

    /// Call every second. Returns the last known link when `app` is a browser the user turned on.
    func link(for app: String?) -> String? {
        let browser = app.flatMap { enabled.contains($0) ? $0 : nil }
        let (ask, link) = state.tick(browser: browser, now: ProcessInfo.processInfo.systemUptime)
        if ask, let browser, let script = Self.script(for: browser) { run(script, browser: browser) }
        return link
    }

    private func run(_ script: String, browser: String) {
        queue.async { [weak self] in
            var error: NSDictionary?
            let url = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue
            // -1743 means the user has not allowed it. Anything else, such as no open window, is just no link.
            let isRefused = error?[NSAppleScript.errorNumber] as? Int == -1743
            let answer: Polling.Answer = isRefused ? .refused : url.flatMap(Self.link).map { .link($0) } ?? .none
            Task { @MainActor in
                guard let self else { return }
                self.state.finish(answer, browser: browser, now: ProcessInfo.processInfo.systemUptime)
                if self.refused != self.state.refused { self.refused = self.state.refused }
            }
        }
    }

    // MARK: - Without side effects

    nonisolated static func script(for browser: String) -> String? {
        guard let known = browsers.first(where: { $0.id == browser }) else { return nil }
        let question: String
        if browser == "com.apple.Safari" {
            question = "get URL of front document"
        } else if known.hidesPrivateWindows {
            question = "if mode of front window is not \"incognito\" then get URL of active tab of front window"
        } else {
            question = "get URL of active tab of front window"
        }
        // The default limit is two minutes, for example while macOS asks for permission.
        return "with timeout of 2 seconds\ntell application id \"\(browser)\"\n\(question)\nend tell\nend timeout"
    }

    /// Host and path. The rest of an address can hold searches, passwords and tokens.
    nonisolated static func link(from url: String) -> String? {
        guard let parts = URLComponents(string: url), ["http", "https"].contains(parts.scheme?.lowercased()),
              var host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = parts.path
        while path.hasSuffix("/") { path.removeLast() }
        return String((host + path).prefix(300))
    }

    /// When to ask, and which link counts meanwhile.
    struct Polling {
        enum Answer { case link(String), none, refused }

        private(set) var refused: Set<String> = []
        private var browser: String?
        private var link: String?
        private var isAsking = false
        private var lastAsked = -TimeInterval.infinity
        private var lastAnswer = -TimeInterval.infinity
        private static let interval: TimeInterval = 5

        mutating func tick(browser: String?, now: TimeInterval) -> (ask: Bool, link: String?) {
            if browser != self.browser {
                self.browser = browser
                link = nil
                lastAsked = -.infinity
            }
            // No answer for two rounds means the browser hangs.
            if now - lastAnswer > 2 * Self.interval { link = nil }
            let ask = browser != nil && !isAsking && now - lastAsked >= Self.interval
            if ask {
                isAsking = true
                lastAsked = now
            }
            return (ask, link)
        }

        mutating func finish(_ answer: Answer, browser: String, now: TimeInterval) {
            isAsking = false
            if case .refused = answer { refused.insert(browser) } else { refused.remove(browser) }
            // The user may have moved to another browser meanwhile.
            guard browser == self.browser else { return }
            lastAnswer = now
            if case .link(let new) = answer { link = new } else { link = nil }
        }
    }
}
