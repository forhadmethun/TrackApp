import AppIntents

/// Shortcuts runs these without opening TrackApp, so they don't use React Native.
struct AppOpenedIntent: AppIntent {
    static let title: LocalizedStringResource = "App opened"
    static let description = IntentDescription("Tells TrackApp which app you opened, and returns your time in it today.")
    static let openAppWhenRun = false

    /// Without this, Shortcuts fills in "Shortcut Input", which is empty in an automation.
    @Parameter(title: "App", description: "The result of Get Current App.", inputConnectionBehavior: .connectToPreviousIntentResult)
    var app: String

    static var parameterSummary: some ParameterSummary { Summary("Show my time in \(\.$app)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let now = Date.now.timeIntervalSince1970
        let app = app.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !app.isEmpty else { throw $app.needsValueError("Choose the result of Get Current App.") }
        let events = try await EventLog.shared.add(AppEvent(app: app, time: now, awake: ProcessInfo.processInfo.systemUptime))
        let text = todayText(app: app, seconds: todaySeconds(events, app: app, now: now))
        await Banners.show(text)
        await Banners.planIsSaved()
        return .result(value: text)
    }
}

struct AppClosedIntent: AppIntent {
    static let title: LocalizedStringResource = "App closed"
    static let description = IntentDescription("Tells TrackApp that you left the app.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        _ = try await EventLog.shared.add(AppEvent(app: nil, time: Date.now.timeIntervalSince1970,
                                                  awake: ProcessInfo.processInfo.systemUptime))
        await Banners.planIsSaved()
        return .result()
    }
}
