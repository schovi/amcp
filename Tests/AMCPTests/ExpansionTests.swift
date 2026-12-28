import Foundation
import Testing
import SQLite3
import AMCPCore
import MessagesReader
@testable import RemindersBackend

@Test func customAbsoluteAlarmsBlockDueChanges() throws {
    let old = DateComponents(year: 2027, month: 1, day: 2, hour: 10)
    let date = try #require(DueDate(old)?.date)
    let other = date.addingTimeInterval(-3600)
    try DueDate.validateAlarms([], beforeChanging: nil)
    try DueDate.validateAlarms([date], beforeChanging: old)
    for alarms in [[other], [date, other], [date, date]] {
        #expect(throws: AMCPError.self) { try DueDate.validateAlarms(alarms, beforeChanging: old) }
    }
    #expect(throws: AMCPError.self) { try DueDate.validateAlarms([date], beforeChanging: nil) }
    #expect(throws: AMCPError.self) { try DueDate.validateAlarms([date], beforeChanging: DateComponents(year: 2027, month: 1, day: 2)) }
}

@Test func unreadThreadPagesExcludeOutgoingReadAndSystemRows() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("chat.db")
    try FileManager.default.copyItem(at: fixture("chat.db"), to: file)
    let reader = MessagesReader(source: file)
    var arguments: Arguments = ["chat_id": .string("chat-1"), "unread_only": .bool(true)]
    try Router.route("messages_thread", policy: Policy()).validate(arguments)
    func page() throws -> [String: JSON] {
        let response = try reader.call("messages_thread", arguments: arguments)
        guard case .object(let result) = response else { throw AMCPError.invalid("Expected thread") }
        return result
    }
    func ids() throws -> [JSON] {
        guard case .array(let rows) = try page()["messages"] else { throw AMCPError.invalid("Expected messages") }
        return rows.compactMap { if case .object(let item) = $0 { item["id"] } else { nil } }
    }
    #expect(try ids() == [.string("m1")])
    var database: OpaquePointer?
    try #require(sqlite3_open(file.path, &database) == SQLITE_OK)
    defer { sqlite3_close(database) }
    try #require(sqlite3_exec(database, """
        ALTER TABLE message ADD COLUMN item_type INTEGER DEFAULT 0;
        INSERT INTO message VALUES ('new', NULL, NULL, 700000003000000000, 0, 0, 1, 0);
        INSERT INTO message VALUES ('system', NULL, NULL, 700000004000000000, 0, 0, 1, 4);
        INSERT INTO chat_message_join VALUES (1, 4), (1, 5);
        """, nil, nil, nil) == SQLITE_OK)
    arguments["limit"] = .number(1)
    #expect(try ids() == [.string("new")])
    arguments["cursor"] = try #require(page()["next_cursor"])
    #expect(try ids() == [.string("m1")])
}

@Test func eventKitPagesPreserveTotalsAndRejectChangedFilters() throws {
    for (tool, key) in [("calendar_events", "events"), ("reminders_search", "reminders")] {
        var arguments: Arguments = ["limit": .number(200)]
        var items = Array(0...200)
        func page() throws -> [String: JSON] {
            let response = try eventKitPage(items, key: key, arguments: arguments, identifier: String.init) { .number(Double($0)) }
            guard case .object(let result) = response else { throw AMCPError.invalid("Expected page") }
            return result
        }
        let first = try page()
        #expect(first["scan_complete"] == .bool(false))
        arguments["cursor"] = try #require(first["next_cursor"])
        try Router.route(tool, policy: Policy()).validate(arguments)
        let last = try page()
        #expect(last["total"] == .number(201))
        #expect(last[key] == .array([.number(200)]))
        #expect(last["scan_complete"] == .bool(true))
        #expect(last["next_cursor"] == nil)
        arguments["query"] = .string("changed")
        #expect(throws: AMCPError.self) { try page() }
        arguments["query"] = nil
        items.removeFirst()
        #expect(throws: AMCPError.self) { try page() }
        arguments["cursor"] = .string("-1")
        #expect(throws: AMCPError.self) { try page() }
    }
}
