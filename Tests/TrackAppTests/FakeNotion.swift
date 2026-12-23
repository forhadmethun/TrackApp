import Foundation
@testable import TrackApp

/// Enough of Notion to sync against: tables, rows, filters and its failures.
@MainActor
final class FakeNotion {
    struct Page { var id: String, table: String, properties: [String: Any], edited: Date, inTrash = false }
    enum Failure { case offline, loseReply, busy, status(Int, String) }

    var now = Date(timeIntervalSince1970: 1_797_000_000)
    var pages: [Page] = []
    var databases: [(id: String, title: String)] = []
    var requests: [(method: String, path: String)] = []
    var bodies = ""
    var waits: [TimeInterval] = []
    /// Used up one per matching request.
    var failures: [(method: String, path: String, failure: Failure)] = []

    func client(_ token: String) -> NotionClient {
        NotionClient(token: token, transport: { [self] in try answer($0, token) }, sleep: { [self] in waits.append($0) })
    }

    func rows(_ title: String) -> [Page] {
        let table = databases.first { $0.title == title }.map { "ds-\($0.id)" }
        return pages.filter { $0.table == table && !$0.inTrash }
    }

    func writes() -> Int { requests.filter { $0.path.hasPrefix("pages") }.count }

    static func text(_ page: Page, _ column: String) -> String {
        let value = page.properties[column] as? [String: Any]
        return ((value?["title"] ?? value?["rich_text"]) as? [[String: Any]] ?? [])
            .compactMap { ($0["text"] as? [String: Any])?["content"] as? String }.joined()
    }

    private func answer(_ request: URLRequest, _ token: String) throws -> (Data, URLResponse) {
        let method = request.httpMethod!, path = String(request.url!.path.dropFirst("/v1/".count))
        requests.append((method, path))
        bodies += String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        guard token == "good" else { return reply(["message": "API token is invalid."], 401) }
        var losesReply = false
        if let index = failures.firstIndex(where: { $0.method == method && path.hasPrefix($0.path) }) {
            switch failures.remove(at: index).failure {
            case .offline: throw URLError(.notConnectedToInternet)
            case .busy: return reply(["message": "slow down"], 429, ["Retry-After": "7"])
            case .status(let code, let message): return reply(["message": message], code)
            case .loseReply: losesReply = true
            }
        }
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let result = handle(method, path.split(separator: "/").map(String.init), body)
        if losesReply { throw URLError(.networkConnectionLost) }
        return result
    }

    private func handle(_ method: String, _ path: [String], _ body: [String: Any]) -> (Data, URLResponse) {
        switch (method, path[0]) {
        case ("GET", "blocks"):
            let blocks: [[String: Any]] = databases.map { ["id": $0.id, "type": "child_database", "child_database": ["title": $0.title]] }
            return reply(["results": [["id": "x", "type": "paragraph"]] + blocks, "has_more": false])
        case ("GET", "databases"):
            return reply(["data_sources": [["id": "ds-\(path[1])"]]])
        case ("POST", "databases"):
            let title = ((body["title"] as! [[String: Any]])[0]["text"] as! [String: Any])["content"] as! String
            databases.append(("db\(databases.count)", title))
            return reply(["data_sources": [["id": "ds-\(databases.last!.id)"]]])
        case ("POST", "data_sources"):
            return query(path[1], body)
        case ("POST", "pages"):
            let table = (body["parent"] as! [String: Any])["data_source_id"] as! String
            pages.append(Page(id: "page\(pages.count)", table: table, properties: body["properties"] as! [String: Any], edited: now))
            return reply(["id": pages.last!.id])
        case ("PATCH", "pages"):
            guard let index = pages.firstIndex(where: { $0.id == path[1] }) else { return reply(["message": "Could not find page"], 404) }
            if pages[index].inTrash { return reply(["message": "Can't edit block that is archived."], 400) }
            pages[index].properties.merge(body["properties"] as? [String: Any] ?? [:]) { $1 }
            if body["in_trash"] as? Bool == true { pages[index].inTrash = true }
            pages[index].edited = now
            return reply(["id": path[1]])
        default:
            return reply(["message": "unknown request"], 400)
        }
    }

    /// Pages of 2 rows, so paging is always in use.
    private func query(_ table: String, _ body: [String: Any]) -> (Data, URLResponse) {
        let filter = body["filter"] as? [String: Any]
        let keys = (filter?["or"] as? [[String: Any]])?.map { ($0["title"] as! [String: Any])["equals"] as! String }
        let since = ((filter?["last_edited_time"] as? [String: Any])?["on_or_after"] as? String).map { try! Date($0, strategy: .iso8601) }
        let found = pages.filter { page in
            page.table == table && !page.inTrash && (keys.map { $0.contains(Self.text(page, "Key")) } ?? true)
                && (since.map { minute(page.edited) >= $0 } ?? true)
        }
        let start = (body["start_cursor"] as? String).flatMap(Int.init) ?? 0, end = min(start + 2, found.count)
        let results: [[String: Any]] = found[start..<end].map { page in
            let properties = page.properties.mapValues { value -> Any in
                var value = value as! [String: Any]
                for kind in ["title", "rich_text"] {
                    value[kind] = (value[kind] as? [[String: Any]])?.map { ["plain_text": ($0["text"] as! [String: Any])["content"]!] }
                }
                return value
            }
            let edited = minute(page.edited).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            return ["id": page.id, "last_edited_time": edited, "properties": properties]
        }
        return reply(["results": results, "has_more": end < found.count, "next_cursor": end < found.count ? String(end) : NSNull()])
    }

    private func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    private func reply(_ json: [String: Any], _ status: Int = 200, _ headers: [String: String] = [:]) -> (Data, URLResponse) {
        (try! JSONSerialization.data(withJSONObject: json),
         HTTPURLResponse(url: URL(string: "https://api.notion.com")!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
}
