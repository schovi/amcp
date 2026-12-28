import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The AMCP icon: a door in an arch. Drawn in code, so the app bundle, the menu bar and the README share one shape.
public enum AppIcon {
    /// Draws the door and its arch into `area`. The context must have its origin at the top left.
    public static func drawGlyph(in context: CGContext, area: CGRect, arch: CGColor, door: CGColor) {
        context.saveGState()
        defer { context.restoreGState() }
        // The coordinates below are on a 24 × 24 grid.
        context.translateBy(x: area.minX, y: area.minY)
        context.scaleBy(x: area.width / 24, y: area.height / 24)
        func opening(radius: CGFloat, bottom: CGFloat) -> CGMutablePath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 12 - radius, y: bottom))
            path.addArc(center: CGPoint(x: 12, y: 11.6), radius: radius, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
            path.addLine(to: CGPoint(x: 12 + radius, y: bottom))
            return path
        }
        context.addPath(opening(radius: 8.6, bottom: 21))
        context.setStrokeColor(arch)
        context.setLineWidth(2.2)
        context.setLineCap(.round)
        context.strokePath()
        let leaf = opening(radius: 4.7, bottom: 22.1)
        leaf.closeSubpath()
        leaf.addEllipse(in: CGRect(x: 12.65, y: 13.7, width: 2.7, height: 2.7))
        context.addPath(leaf)
        context.setFillColor(door)
        context.fillPath(using: .evenOdd)
    }

    /// The app icon on Apple's grid: the tile fills 824 of 1024 points.
    public static func image(pixels: Int) throws -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        guard let space, let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: [color(0x5A59D0), color(0x2B2978)] as CFArray, locations: nil) else { throw failure }
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: CGFloat(pixels) / 1024, y: -CGFloat(pixels) / 1024)
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        context.saveGState()
        context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: tile.minY), end: CGPoint(x: 512, y: tile.maxY), options: [])
        context.restoreGState()
        drawGlyph(in: context, area: CGRect(x: 235, y: 227, width: 554, height: 554), arch: color(0xFFFFFF), door: color(0xFFCB6B))
        guard let image = context.makeImage() else { throw failure }
        return image
    }

    /// No 16 and 32 pixel images: the edges of the tile fall between pixels there, and macOS 26 and later then put it on a gray plate.
    /// macOS scales down the larger ones instead.
    public static func icns() throws -> Data {
        let data = NSMutableData()
        let sizes = [128, 256, 512].flatMap { [($0, 72), ($0 * 2, 144)] }
        guard let destination = CGImageDestinationCreateWithData(data, UTType.icns.identifier as CFString, sizes.count, nil) else { throw failure }
        for (pixels, resolution) in sizes {
            CGImageDestinationAddImage(destination, try image(pixels: pixels), [kCGImagePropertyDPIWidth: resolution, kCGImagePropertyDPIHeight: resolution] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw failure }
        return data as Data
    }

    private static var failure: AMCPError { .unavailable("Could not draw the app icon") }
    private static func color(_ hex: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
