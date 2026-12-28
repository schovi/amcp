import Foundation
import Darwin

/// The file a process started from. macOS identifies a running process by its executable on disk.
public struct ExecutableIdentity: Equatable, Sendable {
    public let device: Int32
    public let inode: UInt64
    public init?(path: String) {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        device = info.st_dev; inode = info.st_ino
    }
}

public enum ExecutableWatch {
    public static let path = Bundle.main.executablePath ?? CommandLine.arguments[0]
    /// The file this process started from. Read it first in `main`: an install that lands before the first read would go unnoticed.
    public static let launchIdentity = ExecutableIdentity(path: path)
    /// True once an executable is back at the path. An installer removes the old app some seconds before the new one arrives.
    public static func isReplaced(at path: String = path, within limit: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: limit)
        while !FileManager.default.isExecutableFile(atPath: path) {
            guard Date() < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return true
    }
    /// Calls `onReplaced` once the executable on disk is no longer the one this process started from.
    /// After an update replaces the executable, macOS can no longer identify the old process and denies it every permission.
    public static func start(every interval: TimeInterval = 2, onReplaced: @escaping @Sendable () -> Void) {
        let original = launchIdentity, path = path
        Thread.detachNewThread {
            while ExecutableIdentity(path: path) == original { Thread.sleep(forTimeInterval: interval) }
            onReplaced()
        }
    }
}
