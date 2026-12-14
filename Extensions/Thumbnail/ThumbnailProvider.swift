import PDFKit
import QuickLookThumbnailing

/// The Finder icon of a `.pmd` file: a picture of its first page.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        guard let source = try? Data(contentsOf: request.fileURL),
              case .pages(let pdf, let pageSize) = QuickLookPages.make(from: source),
              let page = PDFDocument(data: pdf)?.page(at: 0) else {
            // No pages: Finder keeps the generic document icon.
            handler(nil, nil)
            return
        }
        let scale = min(request.maximumSize.width / pageSize.width, request.maximumSize.height / pageSize.height)
        let size = CGSize(width: (pageSize.width * scale).rounded(), height: (pageSize.height * scale).rounded())
        handler(QLThumbnailReply(contextSize: size, currentContextDrawing: {
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(.white)
            context.fill(CGRect(origin: .zero, size: size))
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .mediaBox, to: context)
            return true
        }), nil)
    }
}
