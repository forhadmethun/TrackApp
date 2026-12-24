internal import ExpoModulesCore

/// Gives the screens the sessions of the last week, and lets them ask for banners.
class LiveTimeModule: Module {
    func definition() -> ModuleDefinition {
        AsyncFunction("sessions") { () async -> [[String: Any]] in
            let events = await EventLog.shared.events()
            return sessions(events, now: Date.now.timeIntervalSince1970).map {
                ["app": $0.app, "start": $0.start, "end": $0.end, "isOpen": $0.isOpen]
            }
        }
        AsyncFunction("bannersAllowed") { () async -> Bool in await Banners.isAllowed }
        AsyncFunction("askForBanners") { () async -> Bool in await Banners.ask() }
    }
}
