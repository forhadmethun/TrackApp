internal import ExpoModulesCore

/// Gives the screens the sessions of the last week.
class LiveTimeModule: Module {
    func definition() -> ModuleDefinition {
        AsyncFunction("sessions") { () async -> [[String: Any]] in
            let events = await EventLog.shared.events()
            return sessions(events, now: Date.now.timeIntervalSince1970).map {
                ["app": $0.app, "start": $0.start, "end": $0.end, "isOpen": $0.isOpen]
            }
        }
    }
}
