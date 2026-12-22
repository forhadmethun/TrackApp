import AppKit

@MainActor
final class ActivityMonitor {
    private(set) var currentApp: NSRunningApplication?
    var onChange: ((NSRunningApplication?) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var idleTimer: Timer?
    private var isUserIdle = false

    private let idleThreshold: TimeInterval = 60

    func start() {
        let center = NSWorkspace.shared.notificationCenter

        observers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self.update(app)
            }
        })

        observers.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.update(nil)
            }
        })

        observers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.update(NSWorkspace.shared.frontmostApplication)
            }
        })

        update(NSWorkspace.shared.frontmostApplication)

        idleTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkIdle()
            }
        }
    }

    private func checkIdle() {
        let nowIdle = Self.secondsSinceLastInput() > idleThreshold
        if nowIdle && !isUserIdle {
            isUserIdle = true
            update(nil)
        } else if !nowIdle && isUserIdle {
            isUserIdle = false
            update(NSWorkspace.shared.frontmostApplication)
        }
    }

    /// Keyboard, mouse or scroll input, whichever was last.
    static func secondsSinceLastInput() -> TimeInterval {
        let anyInput = CGEventType(rawValue: ~0)!  // kCGAnyInputEventType, which Swift does not import
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    private func update(_ app: NSRunningApplication?) {
        // Our own windows must not end the session of the app being tracked.
        if app == NSRunningApplication.current { return }
        currentApp = app
        onChange?(app)
    }
}
