import Foundation
import Security

struct NotionError: LocalizedError {
    let status: Int
    let message: String

    var errorDescription: String? {
        switch status {
        case 401: "Notion doesn't accept this token."
        case 403: "The Notion connection may not add content. Allow it under its capabilities in Notion."
        case 404: "The token can't open that page. In Notion, give the connection access to it."
        case 429, 529: "Notion is busy. TrackApp tries again soon."
        default: "Notion answered: \(message)"
        }
    }

    /// The row was deleted in Notion.
    var isGone: Bool { status == 404 || status == 400 && (message.contains("archived") || message.contains("trash")) }
}

/// Sends one request at a time, slower than Notion's limit of 3 a second.
@MainActor
final class NotionClient {
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)

    private let token: String
    private let transport: Transport
    private let sleep: (TimeInterval) async throws -> Void

    init(
        token: String, transport: @escaping Transport = URLSession(configuration: .ephemeral).data(for:),
        sleep: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.token = token
        self.transport = transport
        self.sleep = sleep
    }

    @discardableResult
    func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://api.notion.com/v1/\(path)")!, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2026-03-11", forHTTPHeaderField: "Notion-Version")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        for attempt in 1... {
            try await sleep(0.35)
            let (data, response) = try await transport(request)
            let http = response as? HTTPURLResponse, status = http?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if status == 200 { return json }
            // Notion says how long to wait. Without that, it doesn't want another try.
            if [429, 529].contains(status), attempt < 4,
               let wait = http?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) {
                try await sleep(min(wait, 120))
                continue
            }
            throw NotionError(status: status, message: json["message"] as? String ?? "error \(status)")
        }
        fatalError("The loop only ends by returning or throwing")
    }

    /// Every result of a paged request.
    func query(_ table: String, _ body: [String: Any], each: ([String: Any]) -> Void) async throws {
        var body = body
        body["page_size"] = 100
        while true {
            let page = try await call("POST", "data_sources/\(table)/query", body)
            (page["results"] as? [[String: Any]] ?? []).forEach(each)
            guard page["has_more"] as? Bool == true, let next = page["next_cursor"] as? String else { return }
            body["start_cursor"] = next
        }
    }
}

/// Where the Notion token is kept: the Keychain, except in tests.
struct TokenStore {
    var read: () -> String?
    var save: (String) throws -> Void
    var delete: () -> Void

    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "com.tuum.trackapp.notion", kSecAttrAccount: "token",
    ]

    static let keychain = TokenStore {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    } save: { token in
        SecItemDelete(item as CFDictionary)
        let added = item.merging([kSecValueData: Data(token.utf8), kSecAttrLabel: "TrackApp Notion token"]) { $1 }
        let status = SecItemAdd(added as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    } delete: {
        SecItemDelete(item as CFDictionary)
    }
}
