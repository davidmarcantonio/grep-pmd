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
