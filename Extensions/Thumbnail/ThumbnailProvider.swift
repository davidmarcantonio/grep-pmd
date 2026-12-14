import PDFKit
import QuickLookThumbnailing

/// The icon of a `.pmd` file in Finder and the Files app: a picture of its first page.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        guard let source = try? Data(contentsOf: request.fileURL),
              case .pages(let pdf, let pageSize) = QuickLookPages.make(from: source),
              let page = PDFDocument(data: pdf)?.page(at: 0) else {
            // No pages: the system keeps the generic document icon.
            handler(nil, nil)
            return
        }
        let scale = min(request.maximumSize.width / pageSize.width, request.maximumSize.height / pageSize.height)
        let size = CGSize(width: (pageSize.width * scale).rounded(), height: (pageSize.height * scale).rounded())
        // The context has its origin at the bottom left on every platform, as PDF does.
        handler(QLThumbnailReply(contextSize: size, drawing: { context in
            // On iOS the context is in pixels, not points: fill whatever it holds.
            let canvas = context.boundingBoxOfClipPath
            let fill = canvas.width > 0 ? canvas.width / size.width : 1
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(canvas)
            context.scaleBy(x: scale * fill, y: scale * fill)
            page.draw(with: .mediaBox, to: context)
            return true
        }), nil)
    }
}
