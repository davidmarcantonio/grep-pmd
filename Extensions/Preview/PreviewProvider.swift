#if os(macOS)
import QuickLookUI
#else
import QuickLook
#endif
import UniformTypeIdentifiers

/// The Quick Look preview of a `.pmd` file, in Finder and in the Files app:
/// its pages, laid out by the same engine as the app.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let source = try Data(contentsOf: request.fileURL)
        switch QuickLookPages.make(from: source) {
        case .pages(let pdf, let size):
            return QLPreviewReply(dataOfContentType: .pdf, contentSize: size) { _ in pdf }
        case .problems(let text):
            return QLPreviewReply(dataOfContentType: .plainText, contentSize: CGSize(width: 600, height: 400)) { reply in
                reply.stringEncoding = .utf8
                return Data(text.utf8)
            }
        }
    }
}
