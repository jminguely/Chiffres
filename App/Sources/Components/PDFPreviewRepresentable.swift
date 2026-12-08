import SwiftUI
import PDFKit

/// Native PDFKit preview for live multi-page A4 document and layout rendering.
struct PDFPreviewView: NSViewRepresentable {
    let pdfData: Data?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.minScaleFactor = 0.25
        view.maxScaleFactor = 4.0
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = NSColor.windowBackgroundColor
        return view
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        guard let pdfData else {
            pdfView.document = nil
            return
        }
        // Preserve scroll position when refreshing live layout tweaks
        let currentPageIndex = pdfView.currentPage.flatMap { pdfView.document?.index(for: $0) }
        let newDoc = PDFDocument(data: pdfData)
        pdfView.document = newDoc
        if let idx = currentPageIndex, let doc = newDoc, idx < doc.pageCount, let page = doc.page(at: idx) {
            pdfView.go(to: page)
        }
    }
}
