import Foundation
import CoreGraphics
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Cross-platform (macOS + iOS) receipt PDF builder and on-device analyzer.
/// Converts images into compact archive-ready PDFs and runs 100% on-device
/// Swiss QR-bill detection + Vision OCR text extraction.
public enum ReceiptPDFAnalyzer {
    /// Converts raw image data (JPEG, PNG, HEIC, TIFF, etc.) into a compact single-page archive PDF,
    /// applying EXIF orientation, downscaling to `maxDimension`, and compressing as JPEG.
    public static func pdfData(
        fromImageData imageData: Data,
        maxDimension: CGFloat = 1800,
        jpegQuality: CGFloat = 0.78
    ) -> Data? {
        guard let cgImage = normalizedAndDownscaledCGImage(from: imageData, maxDimension: maxDimension) else {
            return nil
        }
        let data = pdfData(fromCGImages: [cgImage], jpegQuality: jpegQuality)
        return data.isEmpty ? nil : data
    }

    /// Converts one or more already-oriented CGImages into a compact multi-page archive PDF.
    public static func pdfData(
        fromCGImages images: [CGImage],
        jpegQuality: CGFloat = 0.78
    ) -> Data {
        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData) else { return Data() }
        var defaultBox = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &defaultBox, nil) else { return Data() }

        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

        for cg in images {
            let embeddedCG: CGImage
            if let jpegData = encodeJPEG(cg, quality: jpegQuality),
               let provider = CGDataProvider(data: jpegData as CFData),
               let jpegCG = CGImage(
                   jpegDataProviderSource: provider,
                   decode: nil,
                   shouldInterpolate: true,
                   intent: .defaultIntent
               ) {
                embeddedCG = jpegCG
            } else {
                embeddedCG = cg
            }

            let pageW: CGFloat = 595.28
            let aspect = CGFloat(embeddedCG.height) / max(CGFloat(embeddedCG.width), 1)
            let pageH = max(200, min(1200, pageW * aspect))
            var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            let boxData = Data(bytes: &mediaBox, count: MemoryLayout<CGRect>.size) as CFData
            let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: boxData]

            ctx.beginPDFPage(pageInfo as CFDictionary)
            ctx.setFillColor(white)
            ctx.fill(mediaBox)
            ctx.draw(embeddedCG, in: mediaBox)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return pdfData as Data
    }

    /// Extracts Swiss QR-bill payload, embedded PDF text, and Vision OCR fallback on-device.
    public static func analyzePDF(
        data: Data,
        categories: [ExpenseCategory] = [],
        historicalExpenses: [Expense] = []
    ) -> ReceiptExtractionSuggestion {
        guard let doc = PDFDocument(data: data), doc.pageCount > 0 else {
            return ReceiptExtractionSuggestion()
        }

        var combinedText = ""
        for i in 0..<min(doc.pageCount, 3) {
            if let txt = doc.page(at: i)?.string,
               !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                combinedText += txt + "\n"
            }
        }

        var pageIndices: [Int] = [0]
        if doc.pageCount > 1 {
            pageIndices.append(doc.pageCount - 1)
        }

        var detectedQR: SwissQRBillData?
        var ocrText = ""
        for idx in pageIndices {
            guard let page = doc.page(at: idx),
                  let cgImage = renderPageToCGImage(page, targetWidth: 1600) else { continue }
            if detectedQR == nil {
                detectedQR = detectSwissQR(in: cgImage)
            }
            if combinedText.trimmingCharacters(in: .whitespacesAndNewlines).count < 24 {
                ocrText += recognizeText(in: cgImage) + "\n"
            }
        }

        let finalText = combinedText.trimmingCharacters(in: .whitespacesAndNewlines).count >= 24
            ? combinedText
            : (combinedText + "\n" + ocrText)

        return ReceiptTextExtractor.extract(
            fromText: finalText,
            qrData: detectedQR,
            categories: categories,
            historicalExpenses: historicalExpenses
        )
    }

    // MARK: - Private Helpers

    private static func normalizedAndDownscaledCGImage(from data: Data, maxDimension: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension)
        ]
        if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return thumb
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static func encodeJPEG(_ cgImage: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            out as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    private static func renderPageToCGImage(_ page: PDFPage, targetWidth: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(3.0, targetWidth / bounds.width)
        let width = max(1, Int(ceil(bounds.width * scale)))
        let height = max(1, Int(ceil(bounds.height * scale)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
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
