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

    private static let laterIDs = (0..<24).map { "later-\($0)" }

    /// Replaces the planned banners. Doesn't wait, so two events in a row can't mix their banners.
    static func plan(_ banners: [LaterBanner]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: laterIDs)
        center.removeDeliveredNotifications(withIdentifiers: laterIDs)
        for (id, banner) in zip(laterIDs, banners) {
            let content = UNMutableNotificationContent()
            content.body = banner.text
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: banner.after, repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger), withCompletionHandler: nil)
        }
    }

    /// iOS may pause TrackApp when an action ends, so wait until it has the plan.
    static func planIsSaved() async {
        _ = await UNUserNotificationCenter.current().pendingNotificationRequests()
    }
}
