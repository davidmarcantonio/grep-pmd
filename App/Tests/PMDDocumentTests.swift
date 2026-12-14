import PDFKit
import XCTest
@testable import grep_pmd

final class PMDDocumentTests: XCTestCase {
    private func sample(_ path: String) throws -> Data {
        let dir = ProcessInfo.processInfo.environment["SAMPLES_DIR"]
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Samples").path
        return try Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(path))
    }

    func testArticleOpensAsSearchablePDF() throws {
        let document = try PMDDocument(source: sample("article.pmd"))
        XCTAssertTrue(document.info.valid)
        XCTAssertEqual(document.info.title, "A page that does not move")
        let pdf = try XCTUnwrap(document.pdf.flatMap(PDFDocument.init(data:)))
        XCTAssertEqual(pdf.pageCount, document.info.pages)
        XCTAssertFalse(pdf.findString("line", withOptions: .caseInsensitive).isEmpty)
    }

    func testInvalidFileReportsProblems() throws {
        let document = try PMDDocument(source: sample("invalid/missing-end.pmd"))
        XCTAssertFalse(document.info.valid)
        XCTAssertNil(document.pdf)
        XCTAssertFalse(document.info.errors.isEmpty)
    }

    func testFileWithoutFontsIsNotShownButDoesNotThrow() throws {
        let document = try PMDDocument(source: sample("minimal.pmd"))
        XCTAssertNil(document.pdf)
        XCTAssertEqual(document.info.problems.first?.code, "no-font")
    }

    func testPageMakerFileIsRefused() {
        // PageMaker files share the .pmd extension but not the header.
        XCTAssertThrowsError(try PMDDocument(source: Data([0x00, 0x00, 0x99, 0x10, 0x41])))
    }

    func testByteOrderMarkIsAllowed() {
        XCTAssertTrue(PMDEngine.looksLikePMD(Data([0xEF, 0xBB, 0xBF]) + Data("%PMD-0.1\n".utf8)))
    }

    func testPageSizeNames() {
        XCTAssertEqual(PageSizeName.describe(CGSize(width: 595.276, height: 841.89)), "A4 portrait")
        XCTAssertEqual(PageSizeName.describe(CGSize(width: 792, height: 612)), "Letter landscape")
    }
}
