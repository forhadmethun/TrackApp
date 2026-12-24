import AppIntents

/// Shortcuts runs these without opening TrackApp, so they don't use React Native.
struct AppOpenedIntent: AppIntent {
    static let title: LocalizedStringResource = "App opened"
    static let description = IntentDescription("Tells TrackApp which app you opened, and returns your time in it today.")
    static let openAppWhenRun = false

    @Parameter(title: "App", description: "The result of Get Current App.")
    var app: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let now = Date.now.timeIntervalSince1970
        let app = app.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !app.isEmpty else { throw $app.needsValueError("Choose the result of Get Current App.") }
        let events = try await EventLog.shared.add(AppEvent(app: app, time: now))
        return .result(value: todayText(app: app, seconds: todaySeconds(events, app: app, now: now)))
    }
}

struct AppClosedIntent: AppIntent {
    static let title: LocalizedStringResource = "App closed"
    static let description = IntentDescription("Tells TrackApp that you left the app.")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        _ = try await EventLog.shared.add(AppEvent(app: nil, time: Date.now.timeIntervalSince1970))
        return .result()
    }
}
