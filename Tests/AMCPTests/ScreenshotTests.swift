import AppKit
import SwiftUI
import Testing
import UniformTypeIdentifiers
import AMCPCore
@testable import AMCPOnboarding

/// Controls of an offscreen window look inactive. AppKit asks these private methods, so only this test code may use them.
private final class FrontWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    @objc(_hasKeyAppearance) func hasKeyAppearance() -> Bool { true }
    @objc(_hasActiveControls) func hasActiveControls() -> Bool { true }
}

/// Writes the README images from the real views with made-up data. Runs only through `make screenshots`.
/// It never opens the app, so it registers no service and asks for no permission.
@Test(.enabled(if: ProcessInfo.processInfo.environment["AMCP_SCREENSHOTS"] != nil)) @MainActor func writeScreenshots() async throws {
    let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/images")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    // The default blue accent, for this process only. The images must not depend on the settings of the Mac that draws them.
    UserDefaults.standard.setVolatileDomain(["AppleAccentColor": 4], forName: UserDefaults.argumentDomain)
    _ = NSApplication.shared
    try writePNG(NSBitmapImageRep(cgImage: AppIcon.image(pixels: 512)), to: output.appendingPathComponent("icon.png"))
    try writePNG(socialPreview(), to: output.appendingPathComponent("social-preview.png"))
    for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let paths = DataPaths(root: directory)
        var policy = Policy()
        try policy.set(.reminders, .write)
        try policy.save(to: paths.policy)
        let model = try SetupModel(paths: paths, applicationURL: URL(fileURLWithPath: "/Applications/AMCP.app"), checkStatus: {
            .object(["background_service_running": .bool(true), "domains": .object(Dictionary(uniqueKeysWithValues: Domain.apps.map {
                ($0.rawValue, .object(["status": .string($0 == .contacts ? "missing permission" : "ok")]))
            }))])
        }, startBackgroundService: {}, stopBackgroundService: {})
        await model.checkAccess()
        for (pane, file) in [(SettingsPane.reminders, "settings"), (.clients, "connect")] {
            UserDefaults.standard.setVolatileDomain(["AppleAccentColor": 4, SettingsPane.storageKey: pane.rawValue], forName: UserDefaults.argumentDomain)
            let window = FrontWindow(contentRect: .zero, styleMask: SettingsWindow.style, backing: .buffered, defer: false)
            SettingsWindow.fill(window, with: SetupView(model: model))
            try await capture(window, appearance, to: output.appendingPathComponent("\(file)-\(name).png"))
        }

        let alert = SendConfirmation.alert(for: SendPreview(title: "Anna Smith", detail: "Anna Smith (+12025550143) · iMessage", text: "Dinner at 7 still works for me. Should I bring dessert?"))
        // macOS takes the icon from the app bundle. This test runs outside of it.
        alert.icon = NSImage(cgImage: try AppIcon.image(pixels: 512), size: NSSize(width: 256, height: 256))
        alert.layout()
        try await write(alert.window, appearance, to: output.appendingPathComponent("send-dialog-\(name).png"), corner: 26)
    }
}

private func writePNG(_ image: NSBitmapImageRep, to url: URL) throws {
    try #require(image.representation(using: .png, properties: [:])).write(to: url)
}

/// The image that GitHub shows for a link to the repo, in the size that GitHub asks for.
private func socialPreview() throws -> NSBitmapImageRep {
    let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 640, bitsPerSample: 8, samplesPerPixel: 4,
                                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = try #require(NSGraphicsContext(bitmapImageRep: image))
    NSGraphicsContext.current = context
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 1280, height: 640).fill()
    context.cgContext.draw(try AppIcon.image(pixels: 1024), in: CGRect(x: 60, y: 120, width: 400, height: 400))
    func write(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, at point: NSPoint) {
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]).draw(at: point)
    }
    let ink = NSColor(srgbRed: 0.11, green: 0.11, blue: 0.2, alpha: 1), quiet = NSColor(srgbRed: 0.36, green: 0.36, blue: 0.46, alpha: 1)
    write("AMCP", size: 116, weight: .bold, color: ink, at: NSPoint(x: 500, y: 320))
    write("Your AI assistant, your Mac’s apps.", size: 40, weight: .medium, color: ink, at: NSPoint(x: 506, y: 254))
    write("Reminders · Calendar · Notes · Messages · Contacts", size: 28, weight: .regular, color: quiet, at: NSPoint(x: 506, y: 198))
    return image
}

/// The SDK hides this function from Swift. A process may read its own windows without the Screen Recording permission.
@_silgen_name("CGWindowListCreateImage")
private func windowImage(_ bounds: CGRect, _ options: UInt32, _ window: UInt32, _ imageOptions: UInt32) -> Unmanaged<CGImage>?

/// The window server draws the sidebar material, so `cacheDisplay` leaves the sidebar empty. The window stays outside every screen.
@MainActor private func capture(_ window: NSWindow, _ appearance: NSAppearance.Name, to url: URL) async throws {
    window.appearance = NSAppearance(named: appearance)
    window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    window.orderFrontRegardless()
    window.becomeKey()
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(500))
    // Only this window, with its shadow, at full resolution.
    let image = try #require(windowImage(.null, 1 << 3, UInt32(window.windowNumber), 1 << 3)).takeRetainedValue()
    try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url)
}

@MainActor private func write(_ window: NSWindow, _ appearance: NSAppearance.Name, to url: URL, corner: CGFloat = 12) async throws {
    window.appearance = NSAppearance(named: appearance)
    // The frame view holds the title bar too.
    let view = try #require(window.contentView?.superview)
    view.layoutSubtreeIfNeeded()
    window.becomeKey()
    try await Task.sleep(for: .milliseconds(300))
    let content = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: content)
    // The window server normally paints the background, the round corners and the edge.
    let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = try #require(NSGraphicsContext(bitmapImageRep: image))
    window.effectiveAppearance.performAsCurrentDrawingAppearance {
        let edge = NSBezierPath(roundedRect: view.bounds, xRadius: corner, yRadius: corner)
        edge.addClip()
        NSColor.windowBackgroundColor.setFill()
        edge.fill()
        content.draw(in: view.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSColor.separatorColor.setStroke()
        edge.lineWidth = 2
        edge.stroke()
    }
    NSGraphicsContext.restoreGraphicsState()
    try #require(image.representation(using: .png, properties: [:])).write(to: url)
}
