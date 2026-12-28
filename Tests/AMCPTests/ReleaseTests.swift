import Foundation
import Testing
import AMCPCore
@testable import AMCPIPC

@Test func serviceTellsAnUpdateFromADeletedApp() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appendingPathComponent("amcpd").path
    #expect(!ExecutableWatch.isReplaced(at: executable, within: 0.3))
    Thread.detachNewThread {
        Thread.sleep(forTimeInterval: 0.5)
        _ = FileManager.default.createFile(atPath: executable, contents: Data(), attributes: [.posixPermissions: 0o755])
    }
    #expect(ExecutableWatch.isReplaced(at: executable, within: 10))
}

@Test func deletedAppRemovesOnlyItsOwnRegistration() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let paths = DataPaths(root: directory), executable = directory.appendingPathComponent("AMCP.app/Contents/MacOS/amcpd")
    let plist = AgentInstallation.plist(startAtLogin: false, paths: paths)
    try PropertyListSerialization.data(fromPropertyList: AgentInstallation.properties(executable: executable, paths: paths, environment: [:]), format: .xml, options: 0).write(to: plist)
    #expect(!AgentInstallation.removeRegistrations(of: "/elsewhere/AMCP.app/Contents/MacOS/amcpd", paths: paths))
    #expect(FileManager.default.fileExists(atPath: plist.path))
    #expect(AgentInstallation.removeRegistrations(of: executable.path, paths: paths))
    #expect(!FileManager.default.fileExists(atPath: plist.path))
}

@Test func releaseScriptWritesTheCaskAndTrustsOnlyAnAcceptedNotarization() throws {
    let scripts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("scripts")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["python3", "-B", "-c", """
        import sys; sys.path.insert(0, sys.argv[1])
        from release import ROOT, accepted, cask, notes, version
        assert version() == sys.argv[2]
        text = cask('1.2.3', 'a' * 64)
        assert 'version "1.2.3"' in text and 'sha256 "' + 'a' * 64 + '"' in text
        assert 'download/v#{version}/AMCP-#{version}.zip' in text
        changelog = '# Changelog\\n\\n## 1.2.30\\n\\nnew\\n\\n## 1.2.3\\n\\n### Fixed\\n\\n- old\\n\\n## 1.2.2\\n'
        assert notes(changelog, '1.2.30') == 'new' and notes(changelog, '1.2.3') == '### Fixed\\n\\n- old'
        assert notes((ROOT / 'CHANGELOG.md').read_text(), version())
        for missing in ['1.2.2', '1.2', '9.9.9']:
            try: notes(changelog, missing)
            except RuntimeError: continue
            raise AssertionError(missing)
        assert accepted('{"id": "x", "status": "Accepted"}')
        assert not accepted('{"id": "x", "status": "Invalid"}') and not accepted('') and not accepted('Error: offline')
        """, scripts.path, AMCPVersion.current]
    try process.run()
    process.waitForExit()
    #expect(process.terminationStatus == 0)
}

@Test func unlockDoesNothingWithoutTheSigningKeychain() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let process = Process(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["python3", "-B", root.appendingPathComponent("scripts/unlock.py").path]
    process.environment = ProcessInfo.processInfo.environment.merging(["NOTARY_KEYCHAIN": "/tmp/amcp-missing-\(UUID().uuidString)"]) { $1 }
    process.standardOutput = output
    process.standardError = output
    try process.run()
    #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
    process.waitForExit()
    #expect(process.terminationStatus == 0)
}
