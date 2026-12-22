import AppKit
import SwiftUI

/// How the floating timer looks.
struct TimerSettings: Codable, Equatable {
    enum FontStyle: String, Codable, CaseIterable {
        case rounded, standard, mono, serif

        var design: Font.Design {
            switch self {
            case .rounded: .rounded
            case .standard: .default
            case .mono: .monospaced
            case .serif: .serif
            }
        }
    }

    enum Layout: String, Codable, CaseIterable {
        case full, compact, timeOnly
    }

    static let sizeRange: ClosedRange<Double> = 11...56
    static let opacityRange: ClosedRange<Double> = 0.35...1

    var size: Double = 13
    var font = FontStyle.rounded
    var layout = Layout.full
    var opacity: Double = 1
    var isOutside = false
    var showsSeconds = true
    var showsSession = true
}

@MainActor
final class HUDState: ObservableObject {
    @Published var isCollapsed = false
    @Published var isVisible = true
    @Published var settings: TimerSettings { didSet { save(settings, "timerSettings") } }
    @Published var placement: HUDPlacement { didSet { save(placement, "hudPlacement") } }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func load<T: Decodable>(_ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        settings = load("timerSettings") ?? TimerSettings()
        placement = load("hudPlacement") ?? .standard
    }

    /// The minimize button only shrinks the full layout.
    var layout: TimerSettings.Layout {
        settings.layout == .full && isCollapsed ? .compact : settings.layout
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
