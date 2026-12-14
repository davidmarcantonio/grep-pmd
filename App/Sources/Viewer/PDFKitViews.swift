import PDFKit
import SwiftUI

/// The pages, shown by PDFKit.
struct PDFKitView: View {
    let controller: PDFController
    var body: some View { Representable(view: controller.pdfView) }

    #if os(macOS)
    private struct Representable: NSViewRepresentable {
        let view: PDFView
        func makeNSView(context: Context) -> PDFView { view }
        func updateNSView(_ nsView: PDFView, context: Context) {}
    }
    #else
    private struct Representable: UIViewRepresentable {
        let view: PDFView
        func makeUIView(context: Context) -> PDFView { view }
        func updateUIView(_ uiView: PDFView, context: Context) {}
    }
    #endif
}

/// A column of page thumbnails, kept in step with the pages.
struct ThumbnailColumn: View {
    let controller: PDFController

    var body: some View {
        Representable(pdfView: controller.pdfView)
            .background(Palette.sidebar)
            .accessibilityLabel("Page thumbnails")
    }

    #if os(macOS)
    private struct Representable: NSViewRepresentable {
        let pdfView: PDFView
        func makeNSView(context: Context) -> PDFThumbnailView {
            let view = PDFThumbnailView()
            view.pdfView = pdfView
            view.thumbnailSize = CGSize(width: 96, height: 128)
            view.maximumNumberOfColumns = 1
            view.backgroundColor = Palette.sidebarPlatform
            return view
        }
        func updateNSView(_ nsView: PDFThumbnailView, context: Context) {}
    }
    #else
    private struct Representable: UIViewRepresentable {
        let pdfView: PDFView
        func makeUIView(context: Context) -> PDFThumbnailView {
            let view = PDFThumbnailView()
            view.pdfView = pdfView
            view.layoutMode = .vertical
            view.thumbnailSize = CGSize(width: 96, height: 128)
            view.backgroundColor = Palette.sidebarPlatform
            return view
        }
        func updateUIView(_ uiView: PDFThumbnailView, context: Context) {}
    }
    #endif
}
