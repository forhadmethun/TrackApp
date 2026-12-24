import UserNotifications

/// Banners over other apps. iOS allows no timer there.
enum Banners {
    static var isAllowed: Bool {
        get async { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized }
    }

    static func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    /// The same ID each time, so old banners don't pile up.
    static func show(_ text: String) async {
        let content = UNMutableNotificationContent()
        content.body = text
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "opened", content: content, trigger: nil))
    }
}
