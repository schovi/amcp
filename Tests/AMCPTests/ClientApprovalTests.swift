import Foundation
import Darwin
import Testing
import AMCPCore
import AMCPIPC
@testable import AMCPServer

// The MCP client asks the person. These tests run the real path: client, `amcp serve`, socket, service. Every send goes to a mock.

private final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    func add(_ value: String) { lock.withLock { values.append(value) } }
    var all: [String] { lock.withLock { values } }
}

/// One `messages_send` call from a client that declares `capabilities` and answers the question with `answer`. Nil: it never answers.
private struct Outcome { var question: String?; var result = ""; var isError = false; var sent: [String] = []; var dialogs = 0; var audit = "" }

private func send(_ arguments: String = #"{"chat_id":"chat-1","text":"Synthetic hello"}"#, setting: SendApproval = .client, capabilities: String = #"{"elicitation":{}}"#,
                  answer: String? = #""result":{"action":"accept","content":{}}"#, meta: String = "{}", approvalSeconds: TimeInterval = 20,
                  whileAsking: @escaping (DataPaths) throws -> Void = { _ in }) async throws -> Outcome {
    let directory = URL(fileURLWithPath: "/tmp/amcp-approval-\(UUID().uuidString)")
    try privateDirectory(directory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let database = directory.appendingPathComponent("chat.db")
    try FileManager.default.copyItem(at: fixture("chat.db"), to: database)
    let paths = DataPaths(root: directory, messages: database, notes: fixture("NoteStore.sqlite"), contacts: fixture("contacts.json"))
    var policy = Policy()
    try policy.set(.messages, .write)
    policy.sendApproval = setting
    try policy.save(to: paths.policy)
    let sent = Log(), dialogs = Log()
    let sender = MessageSender(receiptDeadline: 0.1, confirm: { _ in dialogs.add("asked"); return false }, send: { mode, target, service, text in sent.add("\(mode)|\(target)|\(service)|\(text)") })
    let socket = directory.appendingPathComponent("s")
    let listener = try LocalSocket.listen(path: socket.path), stopped = Log()
    // A thread of its own: accept blocks, and a machine with few cores has few threads for tasks.
    // It also closes the listener, so it never accepts on a number that another test got in the meantime.
    Thread.detachNewThread {
        defer { close(listener) }
        while let connection = try? LocalSocket.accept(listener) {
            guard stopped.all.isEmpty else { close(connection); return }
            Task.detached {
                defer { close(connection) }
                try? await MCPService.serve(application: await Application(paths: paths, messageSender: sender), input: connection, output: connection)
            }
        }
    }
    defer { stopped.add("stop"); _ = try? LocalSocket.connect(path: socket.path).map { close($0) } }
    let input = Pipe(), output = Pipe()
    let shim = Task.detached {
        try await MCPService.serve(paths: paths, input: input.fileHandleForReading.fileDescriptor, output: output.fileHandleForWriting.fileDescriptor, approvalSeconds: approvalSeconds) { method, params in
            try DaemonClient.request(method, params: params, socket: socket, wait: 2)
        }
        try output.fileHandleForWriting.close()
    }
    func write(_ line: String) throws { try input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8)) }
    try write(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":\#(capabilities),"clientInfo":{"name":"approval-test","version":"1"}}}"#)
    try write(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
    var outcome = Outcome()
    for try await line in output.fileHandleForReading.bytes.lines {
        let message = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        if message["id"] as? Int == 1 {
            try write(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"messages_send","arguments":\#(arguments),"_meta":\#(meta)}}"#)
        } else if message["method"] as? String == "elicitation/create" {
            let parameters = try #require(message["params"] as? [String: Any]), schema = try #require(parameters["requestedSchema"] as? [String: Any])
            #expect(schema["type"] as? String == "object" && (schema["properties"] as? [String: Any])?.isEmpty == true)
            outcome.question = parameters["message"] as? String
            #expect(sent.all.isEmpty)
            try whileAsking(paths)
            let identifier = try JSONSerialization.data(withJSONObject: try #require(message["id"]), options: .fragmentsAllowed)
            if let answer { try write(#"{"jsonrpc":"2.0","id":\#(String(decoding: identifier, as: UTF8.self)),\#(answer)}"#) }
        } else if message["id"] as? Int == 2 {
            let result = try #require(message["result"] as? [String: Any])
            outcome.isError = result["isError"] as? Bool == true
            outcome.result = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
            break
        }
    }
    try input.fileHandleForWriting.close()
    try await shim.value
    outcome.sent = sent.all
    outcome.dialogs = dialogs.all.count
    outcome.audit = try String(contentsOf: paths.audit, encoding: .utf8)
    return outcome
}

/// One at a time: each session runs the client, `amcp serve` and the service in this process, and would starve the timing tests.
@Suite(.serialized) struct ClientApprovalTests {
    @Test func approvalInTheClientSendsExactlyWhatThePersonSaw() async throws {
        let outcome = try await send()
        #expect(outcome.question == "Send to Synthetic chat · Fixture Person (fixture@example.invalid) ·\niMessage?\nSynthetic hello")
        #expect(outcome.sent == ["participant|fixture@example.invalid|iMessage|Synthetic hello"] && outcome.dialogs == 0)
        // The question itself never reaches the client as a result.
        #expect(outcome.result.contains("outcome_unknown") && !outcome.result.contains(ClientApproval.required))
        #expect(outcome.audit.contains(#""result":"client_asked""#) && outcome.audit.contains(#""result":"client_approved""#) && !outcome.audit.contains("Synthetic hello"))
    }

    @Test(arguments: [
        (#""result":{"action":"decline"}"#, "did not approve", "client_declined"),
        (#""result":{"action":"cancel"}"#, "Nobody answered", "client_unanswered"),
        (#""error":{"code":-32601,"message":"no form"}"#, "Nobody answered", "client_unanswered"),
        (#""result":{"action":"maybe"}"#, "Nobody answered", "client_unanswered"),
    ]) func onlyAnAcceptSends(answer: String, message: String, audit: String) async throws {
        let outcome = try await send(answer: answer)
        #expect(outcome.isError && outcome.result.contains(message) && outcome.result.contains("Nothing was sent"))
        #expect(outcome.sent.isEmpty && outcome.dialogs == 0 && outcome.audit.contains(audit))
    }

    @Test func silenceInTheClientSendsNothing() async throws {
        let outcome = try await send(answer: nil, approvalSeconds: 0.3)
        #expect(outcome.question != nil && outcome.isError && outcome.result.contains("Nobody answered") && outcome.sent.isEmpty)
    }

    @Test func theDialogAsksWhenTheClientCannot() async throws {
        // No elicitation, links only, and a text that a client could cut. The mock dialog declines.
        let long = #"{"chat_id":"chat-1","text":"\#(String(repeating: "word ", count: 40))"}"#
        for outcome in [try await send(capabilities: "{}"), try await send(capabilities: #"{"elicitation":{"url":{}}}"#), try await send(long)] {
            #expect(outcome.question == nil && outcome.dialogs == 1 && outcome.sent.isEmpty && outcome.isError)
        }
        // The default setting never asks in the client, even when it could.
        let onMac = try await send(setting: .mac)
        #expect(onMac.question == nil && onMac.dialogs == 1 && onMac.sent.isEmpty)
    }

    @Test func theQuestionShowsTheWholeMessageOrNothing() {
        func question(_ text: String, title: String = "Anna (+12025550143)", detail: String = "Anna (+12025550143) · iMessage") -> String? {
            ClientApproval.question(SendPreview(title: title, detail: detail, text: text))
        }
        #expect(question("Ahoj, přijdu v 7 👋") == "Send to Anna (+12025550143) · iMessage?\nAhoj, přijdu v 7 👋")
        #expect(question("one\ntwo") == "Send to Anna (+12025550143) · iMessage?\none ⏎ two")
        #expect(question("x", title: "Team", detail: "Anna, Bob · group conversation") == "Send to Team · Anna, Bob · group conversation?\nx")
        // Two lines of 70 columns fit. One more word, a word wider than a line, and wide characters do not.
        let line = String(repeating: "a", count: 70)
        #expect(question("\(line) \(line)") != nil)
        for text in ["\(line) \(line) b", line + "a", String(repeating: "👋", count: 36), String(repeating: "\n", count: 80) + "private data"] { #expect(question(text) == nil) }
        // Direction marks, zero-width characters, carriage returns and other line separators.
        for text in ["a\u{202E}b", "a\u{200B}b", "a\rb", "a\u{2028}b", "a\u{1B}[2Kb", "a\tb"] { #expect(question(text) == nil) }
        #expect(question("x", title: "a\u{202E}b") == nil)
    }

    @Test func aClientCannotApproveThroughItsOwnMetadata() async throws {
        let outcome = try await send(capabilities: "{}", meta: #"{"\#(ClientApproval.key)":{"answered":{"draft":"x","answer":"approved"}}}"#)
        #expect(outcome.dialogs == 1 && outcome.sent.isEmpty)
    }

    @Test func anApprovalEndsWhenTheSettingOrTheRecipientChanges() async throws {
        let setting = try await send(whileAsking: { paths in
            var policy = try Policy.load(from: paths.policy)
            policy.sendApproval = .mac
            try policy.save(to: paths.policy)
        })
        let recipient = try await send(whileAsking: { paths in
            let sqlite = Process()
            sqlite.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            sqlite.arguments = [paths.messages.path, "UPDATE chat SET display_name = 'Another chat' WHERE guid = 'chat-1'"]
            try sqlite.run()
            sqlite.waitUntilExit()
            #expect(sqlite.terminationStatus == 0)
        })
        for outcome in [setting, recipient] {
            #expect(outcome.question != nil && outcome.isError && outcome.result.contains("no longer valid") && outcome.sent.isEmpty)
        }
    }

    @Test func aDraftWorksOnceAndExpires() async throws {
        let drafts = SendDrafts(), short = SendDrafts(lifetime: 0)
        let draft = SendDrafts.Draft(arguments: ["text": .string("x")], recipient: [:])
        let id = await drafts.add(draft), old = await short.add(draft)
        #expect(await drafts.take(id) != nil)
        #expect(await drafts.take(id) == nil)
        #expect(await short.take(old) == nil)
    }
}
