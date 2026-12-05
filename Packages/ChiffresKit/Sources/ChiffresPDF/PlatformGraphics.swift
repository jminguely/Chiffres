import Foundation
import CoreGraphics
import CoreText
import ImageIO

#if canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#elseif canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#endif

enum PlatformGraphics {
    static func color(hex: String) -> PlatformColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        return color(red: r, green: g, blue: b, alpha: 1.0)
    }

    static func color(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1.0) -> PlatformColor {
        #if canImport(AppKit)
        return NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    static func color(white: CGFloat, alpha: CGFloat = 1.0) -> PlatformColor {
        #if canImport(AppKit)
        return NSColor(calibratedWhite: white, alpha: alpha)
        #else
        return UIColor(white: white, alpha: alpha)
        #endif
    }

    static func font(family: String, size: CGFloat, bold: Bool) -> PlatformFont {
        #if canImport(AppKit)
        let weight: NSFont.Weight = bold ? .bold : .regular
        if let custom = NSFont(name: bold ? "\(family)-Bold" : family, size: size) {
            return custom
        }
        if let font = NSFontManager.shared.font(withFamily: family, traits: bold ? .boldFontMask : [], weight: bold ? 9 : 5, size: size) {
            return font
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
        #else
        let candidateNames = bold ? ["\(family)-Bold", "\(family) Bold", family] : [family]
        for name in candidateNames {
            if let f = UIFont(name: name, size: size) {
                if bold && !name.lowercased().contains("bold"),
                   let desc = f.fontDescriptor.withSymbolicTraits(.traitBold) {
                    return UIFont(descriptor: desc, size: size)
                }
                return f
            }
        }
        return UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        #endif
    }

    static func namedFont(_ name: String, size: CGFloat, boldFallback: Bool = false) -> PlatformFont {
        #if canImport(AppKit)
        return NSFont(name: name, size: size) ?? (boldFallback ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size))
        #else
        return UIFont(name: name, size: size) ?? (boldFallback ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size))
        #endif
    }

    static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
