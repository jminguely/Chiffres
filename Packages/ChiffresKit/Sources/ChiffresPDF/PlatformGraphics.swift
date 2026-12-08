import Foundation
import CoreGraphics
import CoreText
import ImageIO
import ChiffresCore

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
        font(family: family, size: size, weight: bold ? .bold : .regular, italic: false)
    }

    static func font(family: String, size: CGFloat, weight: CanvasTextWeight, italic: Bool) -> PlatformFont {
        let isBold = (weight == .bold || weight == .semibold)
        #if canImport(AppKit)
        let nsWeight: NSFont.Weight = switch weight {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        let fmWeight: Int = switch weight {
        case .light: 3
        case .regular: 5
        case .medium: 6
        case .semibold: 8
        case .bold: 9
        }
        var traits: NSFontTraitMask = []
        if isBold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }

        if family == "SF Pro" || family == "System" || family.isEmpty {
            let base = NSFont.systemFont(ofSize: size, weight: nsWeight)
            if italic {
                return NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
            }
            return base
        }

        if let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: fmWeight, size: size) {
            return f
        }
        if let f = NSFont(name: family, size: size) {
            var converted = f
            if isBold { converted = NSFontManager.shared.convert(converted, toHaveTrait: .boldFontMask) }
            if italic { converted = NSFontManager.shared.convert(converted, toHaveTrait: .italicFontMask) }
            return converted
        }
        let fallback = NSFont.systemFont(ofSize: size, weight: nsWeight)
        return italic ? NSFontManager.shared.convert(fallback, toHaveTrait: .italicFontMask) : fallback
        #else
        let uiWeight: UIFont.Weight = switch weight {
        case .light: .light
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
        if family == "SF Pro" || family == "System" || family.isEmpty {
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight)
            if italic, let desc = base.fontDescriptor.withSymbolicTraits(.traitItalic) {
                return UIFont(descriptor: desc, size: size)
            }
            return base
        }
        var symTraits: UIFontDescriptor.SymbolicTraits = []
        if isBold { symTraits.insert(.traitBold) }
        if italic { symTraits.insert(.traitItalic) }
        let baseDesc = UIFontDescriptor(fontAttributes: [.family: family])
        let finalDesc = symTraits.isEmpty ? baseDesc : (baseDesc.withSymbolicTraits(symTraits) ?? baseDesc)
        let f = UIFont(descriptor: finalDesc, size: size)
        if f.familyName.lowercased() == family.lowercased() || !f.familyName.isEmpty {
            return f
        }
        return UIFont.systemFont(ofSize: size, weight: uiWeight)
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
