import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A Portable Markdown file. Imported, since the format is not ours to
    /// own. It conforms to UTF-8 text because that is what the file is.
    static let portableMarkdown = UTType(importedAs: "org.portablemarkdown.pmd", conformingTo: .utf8PlainText)
}

/// A `.pmd` file opened for viewing. The file is read, checked and laid out
/// when it opens, and again when it changes on disk; the pages are kept as
/// PDF for PDFKit to show.
struct PMDDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.portableMarkdown]
    static let writableContentTypes: [UTType] = []

    let source: Data
    let info: PMDInfo
    /// The pages as PDF, or nil when the file could not be laid out.
    let pdf: Data?
    /// Why there is no PDF, when the file is valid but export failed.
    let renderError: String?
    /// The lines of the file each page came from, one entry per page.
    let pageLines: [ClosedRange<Int>?]

    init(source: Data) throws {
        guard PMDEngine.looksLikePMD(source) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [
                NSLocalizedDescriptionKey: "This isn't a Portable Markdown file.",
                NSLocalizedRecoverySuggestionErrorKey: "PMD files start with “%PMD-”. Files with the .pmd extension can also come from Adobe PageMaker, which grep-pmd can't open.",
            ])
        }
        let engine = PMDEngine()
        self.source = source
        self.info = try engine.open(source)
        if info.valid {
            do {
                self.pdf = try engine.pdf()
                self.renderError = nil
            } catch {
                self.pdf = nil
                self.renderError = error.localizedDescription
            }
            self.pageLines = PMDEngine.pageLines(source)
        } else {
            self.pdf = nil
            self.renderError = nil
            self.pageLines = []
        }
    }

    /// Reads the file again, for live reload.
    init(contentsOf url: URL) throws {
        try self.init(source: Data(contentsOf: url))
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try self.init(source: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        // grep-pmd only views files.
        throw CocoaError(.fileWriteNoPermission)
    }

    /// The text source, for the source view.
    var sourceText: String { String(decoding: source, as: UTF8.self) }
}

/// The pages as a PDF file, for Share and Export.
struct ExportedPDF: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }
            .suggestedFileName { $0.name }
    }
}

/// The same PDF as a document, for the Export dialog.
struct PDFFile: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
