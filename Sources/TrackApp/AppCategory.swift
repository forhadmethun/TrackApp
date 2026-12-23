import AppKit
import SwiftUI

enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case coding, communication, browsing, other

    var id: Self { self }
    var name: String { rawValue.capitalized }

    /// Checked for contrast and color blindness on light and dark backgrounds.
    var color: Color {
        switch self {
        case .coding: Color(red: 0x33 / 255, green: 0x8C / 255, blue: 0xED / 255)
        case .communication: Color(red: 0xE7 / 255, green: 0x66 / 255, blue: 0x24 / 255)
        case .browsing: Color(red: 0, green: 0xA8 / 255, blue: 0x88 / 255)
        case .other: .gray
        }
    }

    /// Apps that declare no category, or a vague one such as "productivity".
    private static let known: [String: AppCategory] = [
        "com.apple.Safari": .browsing, "com.google.Chrome": .browsing, "org.mozilla.firefox": .browsing,
        "com.microsoft.edgemac": .browsing, "com.brave.Browser": .browsing, "company.thebrowser.Browser": .browsing,
        "com.operasoftware.Opera": .browsing, "com.vivaldi.Vivaldi": .browsing,
        "com.apple.Terminal": .coding, "com.googlecode.iterm2": .coding,
        "com.apple.mail": .communication, "com.apple.MobileSMS": .communication, "com.apple.FaceTime": .communication,
        "com.tinyspeck.slackmacgap": .communication, "com.microsoft.teams2": .communication, "us.zoom.xos": .communication,
        "com.microsoft.Outlook": .communication,
    ]

    /// `declared` is the app's `LSApplicationCategoryType`.
    static func guess(bundleID: String, declared: String?) -> AppCategory {
        if let known = known[bundleID] { return known }
        switch declared {
        case "public.app-category.developer-tools": return .coding
        case "public.app-category.social-networking": return .communication
        default: return .other
        }
    }
}

/// The category of each app: the user's choice, or a guess.
@MainActor
final class CategoryStore: ObservableObject {
    @Published private var chosen: [String: String]
    private var guesses: [String: AppCategory] = [:]
    private let defaults: UserDefaults
    /// The category on another device, asked for apps this Mac doesn't have.
    var elsewhere: (String) -> AppCategory? = { _ in nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        chosen = defaults.dictionary(forKey: "categories") as? [String: String] ?? [:]
    }

    func category(for bundleID: String) -> AppCategory {
        chosen[bundleID].flatMap(AppCategory.init) ?? guess(bundleID)
    }

    func set(_ category: AppCategory, for bundleID: String) {
        chosen[bundleID] = category == guess(bundleID) ? nil : category.rawValue
        defaults.set(chosen, forKey: "categories")
    }

    private func guess(_ bundleID: String) -> AppCategory {
        if let guess = guesses[bundleID] { return guess }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        if app == nil, let elsewhere = elsewhere(bundleID) { return elsewhere }
        let declared = app.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }
        let guess = AppCategory.guess(bundleID: bundleID, declared: declared)
        guesses[bundleID] = guess
        return guess
    }
}
