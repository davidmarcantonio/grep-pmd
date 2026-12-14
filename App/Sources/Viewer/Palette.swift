import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
#else
import UIKit
typealias PlatformColor = UIColor
#endif

/// Blues and greys, after design direction A ("Preview native").
enum Palette {
    /// The ground the pages sit on: blue-grey by day, slate by night.
    static let canvasPlatform = dynamic(light: (0.725, 0.765, 0.812), dark: (0.110, 0.141, 0.200))
    /// The sidebar behind the thumbnails.
    static let sidebarPlatform = dynamic(light: (0.910, 0.925, 0.945), dark: (0.122, 0.165, 0.235))
    /// Search hits on the page.
    static let matchPlatform = PlatformColor(red: 0.184, green: 0.435, blue: 0.871, alpha: 0.28)

    static var canvas: Color { Color(canvasPlatform) }
    static var sidebar: Color { Color(sidebarPlatform) }

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> PlatformColor {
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
}
