import AppKit
import IOKit.pwr_mgt

@MainActor
final class ActivityMonitor {
    private(set) var currentApp: NSRunningApplication?
    var onChange: ((NSRunningApplication?) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var idleTimer: Timer?
    private var isUserIdle = false
    private var isAsleep = false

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
                self?.isAsleep = true
                self?.update(nil)
            }
        })

        observers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isAsleep = false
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
        guard !isAsleep else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let nowIdle = Self.secondsSinceLastInput() > idleThreshold && !Self.keepsDisplayAwake(front)
        if nowIdle && !isUserIdle {
            isUserIdle = true
            update(nil)
        } else if !nowIdle && (isUserIdle || currentApp == nil) {
            // No app without being idle happens after unlocking the screen.
            isUserIdle = false
            update(front)
        }
    }

    /// Calls and videos keep the display awake, so time in them counts without any input.
    /// Only the app in front matters: a keep-awake tool in the background is not use.
    private static func keepsDisplayAwake(_ app: NSRunningApplication?) -> Bool {
        var copied: Unmanaged<CFDictionary>?
        guard let app, IOPMCopyAssertionsByProcess(&copied) == kIOReturnSuccess,
              let assertions = copied?.takeRetainedValue() as? [Int: [[String: Any]]] else { return false }
        return keepsDisplayAwake(pid: Int(app.processIdentifier), assertions: assertions)
    }

    static func keepsDisplayAwake(pid: Int, assertions: [Int: [[String: Any]]]) -> Bool {
        (assertions[pid] ?? []).contains {
            // The second name is the older one for the same request.
            ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains($0[kIOPMAssertionTypeKey] as? String)
                && ($0[kIOPMAssertionLevelKey] as? Int ?? 0) > 0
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
        // The lock screen is not use.
        let app = app?.bundleIdentifier == "com.apple.loginwindow" ? nil : app
        currentApp = app
        onChange?(app)
    }
}
