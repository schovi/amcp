import Foundation
import Testing
import AMCPCore
import AMCPIPC
import ImageIO

@Test func setupBundleContainsUsageMetadataAndCompanionExecutables() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appendingPathComponent("source")
    try privateDirectory(source)
    for executable in SetupBundle.executables {
        let file = source.appendingPathComponent(executable)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
    let paths = DataPaths(root: directory.appendingPathComponent("data"))
    let application = try SetupBundle.prepare(sourceDirectory: source, paths: paths)
    let info = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: application.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any])
    #expect(info["CFBundleIdentifier"] as? String == SetupBundle.identifier)
    #expect(info["CFBundleExecutable"] as? String == "amcpd")
    #expect(info["NSRemindersFullAccessUsageDescription"] as? String == SetupBundle.remindersUsage)
    #expect(info["NSCalendarsFullAccessUsageDescription"] as? String == SetupBundle.calendarUsage)
    #expect(info["NSContactsUsageDescription"] as? String == SetupBundle.contactsUsage)
    #expect(info["NSAppleEventsUsageDescription"] as? String == SetupBundle.messagesUsage)
    #expect(info["LSUIElement"] as? Bool == true)
    let iconFile = application.appendingPathComponent("Contents/Resources/\(try #require(info["CFBundleIconFile"] as? String)).icns")
    let icon = try #require(CGImageSourceCreateWithURL(iconFile as CFURL, nil))
    let widths = (0..<CGImageSourceGetCount(icon)).compactMap { CGImageSourceCreateImageAtIndex(icon, $0, nil)?.width }
    #expect(Set(widths) == [128, 256, 512, 1024])
    for executable in SetupBundle.executables {
        #expect(FileManager.default.isExecutableFile(atPath: application.appendingPathComponent("Contents/MacOS/\(executable)").path))
    }
    #expect(!FileManager.default.fileExists(atPath: paths.policy.path))
    let identity = try FileManager.default.attributesOfItem(atPath: application.path)[.systemFileNumber] as? UInt64
    let unchanged = try SetupBundle.prepare(sourceDirectory: source, paths: paths)
    #expect(unchanged == application)
    #expect(try FileManager.default.attributesOfItem(atPath: unchanged.path)[.systemFileNumber] as? UInt64 == identity)
    try Data("#!/bin/sh\nexit 1\n".utf8).write(to: source.appendingPathComponent("amcpd"))
    let updated = try SetupBundle.prepare(sourceDirectory: source, paths: paths)
    #expect(try String(contentsOf: updated.appendingPathComponent("Contents/MacOS/amcpd"), encoding: .utf8).contains("exit 1"))
}

@Test func appIconShowsADoorWithAHandleInAnArch() throws {
    let image = try AppIcon.image(pixels: 1024)
    let bytes = try #require(image.dataProvider?.data as Data?)
    func pixel(_ x: Int, _ y: Int) -> [UInt8] { let start = y * image.bytesPerRow + x * 4; return Array(bytes[start..<start + 4]) }
    #expect(pixel(20, 20)[3] == 0) // Outside the tile.
    #expect(pixel(512, 296) == [255, 255, 255, 255]) // The top of the arch.
    #expect(pixel(512, 700) == [255, 203, 107, 255]) // The door.
    let handle = pixel(558, 574)
    #expect(handle[2] > handle[0] && handle[3] == 255) // The handle is a hole: the tile behind it is indigo.
}

@Test func setupBundleRejectsMissingBinariesAndUnmanagedDestination() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let paths = DataPaths(root: directory.appendingPathComponent("data"))
    #expect(throws: AMCPError.self) { try SetupBundle.prepare(sourceDirectory: directory, paths: paths) }
    for executable in SetupBundle.executables {
        let file = directory.appendingPathComponent(executable)
        try Data("fixture".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
    try privateDirectory(paths.root.appendingPathComponent("AMCP.app"))
    let marker = paths.root.appendingPathComponent("AMCP.app/keep.txt")
    try Data("preserve".utf8).write(to: marker)
    #expect(throws: AMCPError.self) { try SetupBundle.prepare(sourceDirectory: directory, paths: paths) }
    #expect(try String(contentsOf: marker, encoding: .utf8) == "preserve")
}
