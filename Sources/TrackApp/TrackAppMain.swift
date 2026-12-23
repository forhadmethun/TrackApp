import AppKit
import SwiftUI
import ServiceManagement
import UserNotifications

@main
@MainActor
struct TrackAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    // Core
    let monitor = ActivityMonitor()
    let tracker = UsageTracker()
    let dataStore = DataStore()

    // UI controllers
    let hudState = HUDState()
    let panelController = FloatingPanelController()
    let hudController = AppTimerHUDController()
    private lazy var settingsWindow = AppWindow("TrackApp Settings", autosaveName: "settings") { [hudState, limits, dataStore, browserTab, activities, sync, phone] in
        SettingsView(state: hudState, limits: limits, store: dataStore, browserTab: browserTab, activities: activities, sync: sync,
                     phone: phone)
    }
    private let categories = CategoryStore()
    private let limits = LimitStore()
    private let browserTab = BrowserTab()
    private let activities = ActivityStore()
    private let others = OtherDevices()
    private lazy var phone = PhoneUsage(others: others)
    private lazy var sync = NotionSync(store: dataStore, others: others, categories: categories, activities: activities)
    private lazy var reportsWindow = AppWindow("TrackApp Reports", autosaveName: "reports", resizableFrom: NSSize(width: 860, height: 660)) { [dataStore, categories, activities, others] in
        ReportsView(store: dataStore, categories: categories, activities: activities, others: others)
    }

    // Timers
    var tickTimer: Timer?
    var flushTimer: Timer?
    private var syncTimer: Timer?
    private var phoneTimer: Timer?
    private var hourlyDigest = HourlyDigest(now: Date())

    // Menu bar
    var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private let summary = NSPopover()
    var launchAtLoginItem: NSMenuItem?

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 1. Restore today's persisted usage before the tracker starts ticking.
        dataStore.restoreToday(into: tracker)

        // 2. Start live tracking.
        monitor.onChange = { [weak self] app in
            guard let self else { return }
            self.tick(app)
        }
        monitor.start()

        // 1 Hz tick keeps the current app's counter advancing and notices a new day or hour.
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.dataStore.rollOverIfNeeded(self.tracker)
                self.tick(self.monitor.currentApp)
                let elsewhere = self.others.seconds(on: DataStore.dayString())
                if self.tracker.elsewhere != elsewhere { self.tracker.elsewhere = elsewhere }
                if self.hourlyDigest.isDue(now: Date()) { self.sendHourlyDigest() }
                self.notifyPassedLimit()
            }
        }

        // 3. Save every 30 s so a force-quit loses at most 30 s of data.
        flushTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.flushNow()
            }
        }

        // 4. Sync every 2.5 minutes, so the other Mac is at most about 5 minutes behind.
        categories.elsewhere = { [others] in others.categories[$0] }
        syncNow()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 150, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.syncNow() }
        }
        Task { await phone.refresh() }
        phoneTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.phone.refresh() }
        }

        // 5. Show UI.
        panelController.show(tracker: tracker, hudState: hudState)
        hudController.show(tracker: tracker, state: hudState, limits: limits)
        setupStatusBar()
        setupMainMenu()

        // 6. Ask to send the hourly usage digest.
        requestNotificationPermission()
    }

    private func tick(_ app: NSRunningApplication?) {
        let isPaused = isUsingOwnWindow
        let link = browserTab.link(for: isPaused ? nil : app?.bundleIdentifier)
        tracker.tick(currentApp: app, link: link, paused: isPaused)
    }

    // MARK: - Quit

    func applicationWillTerminate(_ notification: Notification) {
        flushNow()
    }

    // MARK: - Flush helpers

    private func flushNow() {
        dataStore.flush(tracker)
    }

    private func syncNow() {
        guard sync.config != nil else { return }
        flushNow()
        Task { await sync.sync() }
    }

    // MARK: - Hourly notifications

    private func requestNotificationPermission() {
        let center = UNUserNotificationCenter.current()
        // Earlier versions scheduled a repeating digest with fixed text.
        center.removePendingNotificationRequests(withIdentifiers: ["trackapp.hourly"])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyPassedLimit() {
        guard !isUsingOwnWindow, let usage = tracker.currentUsage, let limit = limits.passedLimit(usage),
              limits.shouldNotify(usage, day: DataStore.dayString()) else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(usage.name) limit reached"
        content.body = "You set a limit of \(TimeText.short(limit)) a day."
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "trackapp.limit.\(usage.id)", content: content, trigger: nil)
        )
    }

    private func sendHourlyDigest() {
        guard tracker.totalSeconds > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "TrackApp — Hourly Digest"
        content.body  = hourlyNotificationBody()
        content.sound = .default
        // interruptionLevel = .passive makes banner auto-dismiss quickly without sound interrupt.
        content.interruptionLevel = .passive
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "trackapp.hourly", content: content, trigger: nil)
        )
    }

    private func hourlyNotificationBody() -> String {
        let top = tracker.sortedTopApps.prefix(3).map { app in
            "\(app.name) \(TimeText.short(app.seconds))"
        }.joined(separator: " · ")
        let total = TimeText.short(tracker.totalSeconds)
        return top.isEmpty
            ? "Total tracked: \(total)"
            : "Total \(total)   \(top)"
    }

    /// True while a TrackApp window or dialog is in use. The floating panels don't count.
    private var isUsingOwnWindow: Bool {
        guard NSApp.isActive, let window = NSApp.keyWindow else { return false }
        return window.level != .floating
    }

    // MARK: - Status bar

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            let img = NSImage(systemSymbolName: "hourglass.circle.fill",
                              accessibilityDescription: "TrackApp")
            img?.isTemplate = true
            button.image = img
            button.toolTip = "Click for today's summary, right-click for the menu"
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let menu = NSMenu()

        addItem(menu, title: "Show / Hide Sidebar",    action: #selector(toggleSidebar),   key: "s")
        addItem(menu, title: "Show / Hide App Timer",  action: #selector(toggleHUDAction), key: "t")
        addItem(menu, title: "Reset Today's Stats",    action: #selector(resetStats),      key: "r")

        menu.addItem(.separator())
        addItem(menu, title: "Reports...",             action: #selector(showReports),     key: "")
        addItem(menu, title: "Settings...",            action: #selector(showSettings),    key: ",")

        let loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = launchAtLoginEnabled ? .on : .off
        launchAtLoginItem = loginItem
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit TrackApp",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusMenu = menu
        summary.behavior = .transient
        summary.delegate = self
    }

    @objc private func statusItemClicked() {
        guard let statusItem, let button = statusItem.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            // An attached menu would open on every click, so attach it only for this one.
            statusItem.menu = statusMenu
            button.performClick(nil)
            statusItem.menu = nil
        } else if summary.isShown {
            summary.performClose(nil)
        } else {
            showSummary(under: button)
        }
    }

    private func showSummary(under button: NSStatusBarButton) {
        let content = NSHostingController(rootView: TodaySummaryView(
            tracker: tracker,
            hudState: hudState,
            limits: limits,
            categories: categories,
            activities: activities,
            store: dataStore,
            others: others,
            openReports: { [weak self] in self?.showReports(); self?.summary.close() },
            openSettings: { [weak self] in self?.showSettings(); self?.summary.close() }
        ))
        content.sizingOptions = .preferredContentSize
        summary.contentViewController = content
        NSApp.activate()
        summary.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        content.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        // A closed popover keeps its view, which would redraw every second.
        summary.contentViewController = nil
        // Give the keyboard back, unless another TrackApp window took over or the user already moved on.
        if NSApp.isActive, !NSApp.windows.contains(where: { $0.isVisible && $0.level == .normal && $0.canBecomeMain }) {
            monitor.currentApp?.activate()
        }
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, title: String, action: Selector, key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    /// Never shown for a menu bar app, but it gives the app's windows their shortcuts.
    private func setupMainMenu() {
        let appMenu = NSMenu()
        addItem(appMenu, title: "Settings...", action: #selector(showSettings), key: ",")
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit TrackApp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let item = NSMenuItem()
        item.submenu = appMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(item)
        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu actions

    @objc func showSettings()     { flushNow(); settingsWindow.show() }
    @objc func showReports()      { flushNow(); syncNow(); reportsWindow.show() }
    @objc func toggleSidebar()    { panelController.toggleVisibility() }
    @objc func toggleHUDAction()  { hudState.isVisible.toggle() }
    @objc func resetStats() {
        let alert = NSAlert()
        alert.messageText = "Reset today's stats?"
        alert.informativeText = "This deletes the time tracked today. You can't undo it."
        alert.addButton(withTitle: "Reset").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        tracker.reset()
        flushNow()
    }

    // MARK: - Launch at login

    private var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @objc func toggleLaunchAtLogin() {
        do {
            if launchAtLoginEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change login item"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
        launchAtLoginItem?.state = launchAtLoginEnabled ? .on : .off
    }
}
