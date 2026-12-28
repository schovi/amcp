import Foundation
import CryptoKit

/// EventKit refetches each page. Reject a changed boundary instead of silently skipping or repeating rows.
public func eventKitPage<Item>(_ items: [Item], key: String, arguments: Arguments, fields: [String: JSON] = [:],
                              identifier: (Item) -> String, render: (Item) -> JSON) throws -> JSON {
    let limit = try arguments.limit()
    func cursor(_ offset: Int) throws -> String {
        let filters = arguments.filter { $0.key != "cursor" && $0.key != "limit" }
        let boundary = JSON.array([.string(key), .object(filters), .object(fields), .string(identifier(items[offset - 1]))])
        let digest = try SHA256.hash(data: Data(boundary.encoded().utf8))
        return "\(offset):\(Data(digest).base64EncodedString())"
    }
    var start = 0
    if let token = arguments["cursor"]?.string {
        guard let offset = Int(token.prefix { $0 != ":" }), offset > 0, offset <= items.count,
              try cursor(offset) == token else { throw AMCPError.invalid("Invalid or stale cursor. Restart without cursor.") }
        start = offset
    }
    let page = items[start...].prefix(limit)
    var result = fields
    result[key] = .array(page.map(render))
    result["total"] = .number(Double(items.count))
    result["scan_complete"] = .bool(page.endIndex == items.count)
    if page.endIndex < items.count { result["next_cursor"] = .string(try cursor(page.endIndex)) }
    return .object(result)
}
