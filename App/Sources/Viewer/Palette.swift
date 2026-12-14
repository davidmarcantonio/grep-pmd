import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

/// Blues and greys. Pages sit on a drafting desk: a blue-grey ground with a
/// faint 24-point grid, which is what sets grep-pmd apart from a plain
/// document viewer.
enum Palette {
    typealias RGB = (Double, Double, Double)

    private static let deskLight: RGB = (0.773, 0.816, 0.867)
    private static let gridLight: RGB = (0.737, 0.784, 0.839)
    private static let deskDark: RGB = (0.110, 0.141, 0.200)
    private static let gridDark: RGB = (0.141, 0.176, 0.243)

    /// The desk under the pages, without the grid.
    static let canvasPlatform = dynamic(light: deskLight, dark: deskDark)
    /// The desk with its grid, for PDFKit's background.
    static let deskPlatform: PlatformColor = {
        let light = pattern(base: deskLight, line: gridLight)
        let dark = pattern(base: deskDark, line: gridDark)
        #if os(macOS)
        return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
        #else
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
        #endif
    }()
    /// The sidebar and status bar.
    static let sidebarPlatform = dynamic(light: (0.890, 0.914, 0.941), dark: (0.122, 0.165, 0.235))
    /// Search hits on the page.
    static let matchPlatform = PlatformColor(red: 0.122, green: 0.373, blue: 0.784, alpha: 0.28)

    static var canvas: Color { Color(canvasPlatform) }
    static var sidebar: Color { Color(sidebarPlatform) }
    static var match: Color { Color(red: 0.839, green: 0.894, blue: 1.0).opacity(0.9) }
    static var source: Color { Color(dynamic(light: (0.973, 0.980, 0.988), dark: (0.086, 0.110, 0.157))) }
    static var lineNumber: Color { Color(dynamic(light: (0.604, 0.651, 0.710), dark: (0.400, 0.447, 0.522))) }
    static var metaText: Color { Color(dynamic(light: (0.416, 0.310, 0.690), dark: (0.690, 0.600, 0.930))) }
    static var fold: Color { Color(dynamic(light: (0.890, 0.914, 0.941), dark: (0.160, 0.200, 0.270))) }

    private static func dynamic(light: RGB, dark: RGB) -> PlatformColor {
        #if os(macOS)
        NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        }
        #else
        UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        }
        #endif
    }

    /// A 24-point tile: the desk colour with a one-point line on two edges.
    private static func pattern(base: RGB, line: RGB) -> PlatformColor {
        let size = CGSize(width: 24, height: 24)
        func draw(_ context: CGContext) {
            context.setFillColor(CGColor(srgbRed: base.0, green: base.1, blue: base.2, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            context.setFillColor(CGColor(srgbRed: line.0, green: line.1, blue: line.2, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: 1))
            context.fill(CGRect(x: 0, y: 0, width: 1, height: size.height))
        }
        #if os(macOS)
        let image = NSImage(size: size, flipped: false) { _ in
            if let context = NSGraphicsContext.current?.cgContext { draw(context) }
            return true
        }
        return NSColor(patternImage: image)
        #else
        let image = UIGraphicsImageRenderer(size: size).image { draw($0.cgContext) }
        return UIColor(patternImage: image)
        #endif
    }
}
