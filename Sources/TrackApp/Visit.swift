import Foundation

/// One stretch of time in an app. Times are whole seconds since 1970.
struct Visit: Codable, Equatable {
    let app: String
    let start: Int
    var end: Int

    var seconds: Int { end - start }
}
