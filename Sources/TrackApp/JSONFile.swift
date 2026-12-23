import Foundation

/// A JSON file. One that can't be read is moved out of the way, so saving never destroys it.
struct JSONFile<Content: Codable> {
    let url: URL
    private var canSave = true

    init(url: URL) { self.url = url }

    mutating func load(now: Date = Date()) -> Content? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            return try JSONDecoder().decode(Content.self, from: Data(contentsOf: url))
        } catch {
            let name = "\(url.deletingPathExtension().lastPathComponent)-unreadable-\(Int(now.timeIntervalSince1970)).json"
            do {
                try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
            } catch {
                canSave = false
            }
            return nil
        }
    }

    func save(_ content: Content) {
        guard canSave, let data = try? JSONEncoder().encode(content) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
