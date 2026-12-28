import Foundation
import AMCPCore

/// How the MCP client takes part in the approval of a message. `amcp serve` sends it to the service next to the tool arguments.
/// The model cannot set it: `amcp serve` forwards only the name and the arguments of a call.
public enum ClientApproval: Codable, Equatable, Sendable {
    public enum Answer: String, Codable, Sendable { case approved, declined, unanswered }
    /// The client can show a question to the person.
    case canAsk
    /// The outcome of the question that the service returned with `draft`.
    case answered(draft: String, answer: Answer)

    /// The `_meta` key of a `tools/call` request between `amcp serve` and the service.
    static let key = "cz.schovi.amcp/approval"
    /// The result status that asks `amcp serve` to show `message` to the person. It never reaches the client.
    static let required = "approval_required"

    /// The recipient and the full text, or nil when a client could hide a part: a person must not approve text they did not see.
    /// Claude Code 2.1.358 shows three lines of a question and cuts each one at the width of the terminal, form fields included.
    static func question(_ preview: SendPreview) -> String? {
        let recipient = preview.detail.hasPrefix(preview.title) ? preview.detail : "\(preview.title) · \(preview.detail)"
        let text = preview.text.replacingOccurrences(of: "\n", with: " ⏎ ")
        // Invisible characters can reorder or hide text. The dialog on the Mac shows such a message in a plain text box.
        let invisible = CharacterSet.controlCharacters.union(.newlines)
        guard (recipient + text).unicodeScalars.allSatisfy({ !invisible.contains($0) }) else { return nil }
        let lines = wrapped("Send to \(recipient)?") + wrapped(text)
        return lines.count <= 3 && lines.allSatisfy { width($0) <= columns } ? lines.joined(separator: "\n") : nil
    }
    private static let columns = 70
    /// Emoji and East Asian characters take two columns in a terminal.
    private static func width(_ text: String) -> Int { text.reduce(0) { $0 + ($1.unicodeScalars.contains { $0.value >= 0x1100 } ? 2 : 1) } }
    private static func wrapped(_ text: String) -> [String] {
        text.components(separatedBy: " ").reduce(into: []) { lines, word in
            if let last = lines.last, width(last) + 1 + width(word) <= columns { lines[lines.count - 1] = "\(last) \(word)" } else { lines.append(word) }
        }
    }
}

/// Messages that wait for the answer of a person in the MCP client.
/// Process-wide, because each request arrives on its own connection. In memory only: a restart drops them, and nothing is sent.
actor SendDrafts {
    struct Draft { let arguments: Arguments; let recipient: [String: JSON]; let created = Date() }
    static let shared = SendDrafts()
    private let lifetime: TimeInterval
    private var drafts: [String: Draft] = [:]
    init(lifetime: TimeInterval = 300) { self.lifetime = lifetime }

    func add(_ draft: Draft) -> String {
        drafts = drafts.filter { Date().timeIntervalSince($0.value.created) < lifetime }
        let id = UUID().uuidString
        drafts[id] = draft
        return id
    }
    /// A draft works once, also when it is too old.
    func take(_ id: String) -> Draft? {
        guard let draft = drafts.removeValue(forKey: id), Date().timeIntervalSince(draft.created) < lifetime else { return nil }
        return draft
    }
}
