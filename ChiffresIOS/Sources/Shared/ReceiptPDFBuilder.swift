import Foundation
import UIKit
import PDFKit
import Vision
import ChiffresCore

/// Converts scanned/picked images into compact archive-ready PDFs and runs 100% on-device
/// Swiss QR-bill detection + Vision OCR text extraction.
public enum ReceiptPDFBuilder {
    public static func pdfData(from images: [UIImage], maxDimension: CGFloat = 1800, jpegQuality: CGFloat = 0.78) -> Data {
        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData) else { return Data() }
        var defaultBox = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &defaultBox, nil) else { return Data() }

        for img in images {
            let normalized = normalizedAndDownscaled(img, maxDimension: maxDimension)
            let cgImage: CGImage?
            if let jpegData = normalized.jpegData(compressionQuality: jpegQuality),
               let provider = CGDataProvider(data: jpegData as CFData),
               let jpegCG = CGImage(
                   jpegDataProviderSource: provider,
                   decode: nil,
                   shouldInterpolate: true,
                   intent: .defaultIntent
               ) {
                cgImage = jpegCG
            } else {
                cgImage = normalized.cgImage
            }
            guard let cg = cgImage else { continue }

            let pageW: CGFloat = 595.28
            let aspect = CGFloat(cg.height) / max(CGFloat(cg.width), 1)
            let pageH = max(200, min(1200, pageW * aspect))
            var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            let boxData = Data(bytes: &mediaBox, count: MemoryLayout<CGRect>.size) as CFData
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: boxData]

            ctx.beginPDFPage(pageInfo as CFDictionary)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(mediaBox)
            ctx.draw(cg, in: mediaBox)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return pdfData as Data
    }

    public static func analyzePDF(
        data: Data,
        categories: [ExpenseCategory] = [],
        historicalExpenses: [Expense] = []
    ) -> ReceiptExtractionSuggestion {
        guard let doc = PDFDocument(data: data), doc.pageCount > 0 else { return ReceiptExtractionSuggestion() }

        var combinedText = ""
        for i in 0..<min(doc.pageCount, 3) {
            if let txt = doc.page(at: i)?.string, !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                combinedText += txt + "\n"
            }
        }

        var pageIndices: [Int] = [0]
        if doc.pageCount > 1 { pageIndices.append(doc.pageCount - 1) }

        var detectedQR: SwissQRBillData?
        var ocrText = ""
        for idx in pageIndices {
            guard let page = doc.page(at: idx),
                  let cgImage = renderPageToCGImage(page, targetWidth: 1600) else { continue }
            if detectedQR == nil { detectedQR = detectSwissQR(in: cgImage) }
            if combinedText.trimmingCharacters(in: .whitespacesAndNewlines).count < 24 {
                ocrText += recognizeText(in: cgImage) + "\n"
            }
        }

        let finalText = combinedText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 24
            ? combinedText : (combinedText + "\n" + ocrText)

        return ReceiptTextExtractor.extract(
            fromText: finalText, qrData: detectedQR,
            categories: categories, historicalExpenses: historicalExpenses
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

    private static func renderPageToCGImage(_ page: PDFPage, targetWidth: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(3.0, targetWidth / bounds.width)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.translateBy(x: 0, y: size.height)
            ctx.cgContext.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: ctx.cgContext)
        }.cgImage
    }

    private static func detectSwissQR(in cgImage: CGImage) -> SwissQRBillData? {
        let req = VNDetectBarcodesRequest()
        req.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([req])
        for obs in req.results ?? [] {
            if let payload = obs.payloadStringValue, let parsed = SwissQRBillParser.parse(payload) {
                return parsed
            }
        }
        return nil
    }

    private static func recognizeText(in cgImage: CGImage) -> String {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["fr-CH", "de-CH", "en-US"]
        try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
