import Foundation
import UIKit
import ChiffresCore

/// iOS wrapper around `ReceiptPDFAnalyzer` that accepts `UIImage` inputs from camera scans & Photos picker.
public enum ReceiptPDFBuilder {
    public static func pdfData(from images: [UIImage], maxDimension: CGFloat = 1800, jpegQuality: CGFloat = 0.78) -> Data {
        let cgImages = images.compactMap { normalizedAndDownscaled($0, maxDimension: maxDimension).cgImage }
        return ReceiptPDFAnalyzer.pdfData(fromCGImages: cgImages, jpegQuality: jpegQuality)
    }

    public static func analyzePDF(
        data: Data,
        categories: [ExpenseCategory] = [],
        historicalExpenses: [Expense] = []
    ) -> ReceiptExtractionSuggestion {
        ReceiptPDFAnalyzer.analyzePDF(
            data: data,
            categories: categories,
            historicalExpenses: historicalExpenses
        )
    }

    private static func normalizedAndDownscaled(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let needsScale = longest > maxDimension
        let needsOrientationFix = image.imageOrientation != .up
        guard needsScale || needsOrientationFix else { return image }

        let scale = needsScale ? (maxDimension / longest) : 1.0
        let newSize = CGSize(
            width: max(1, floor(image.size.width * scale)),
            height: max(1, floor(image.size.height * scale))
        )
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: newSize, format: fmt).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: newSize))
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
