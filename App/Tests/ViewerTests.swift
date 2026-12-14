import PDFKit
import SwiftUI
import XCTest
@testable import grep_pmd

final class ViewerTests: XCTestCase {
    private var samples: URL {
        let dir = ProcessInfo.processInfo.environment["SAMPLES_DIR"]
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Samples").path
        return URL(fileURLWithPath: dir)
    }

    func testPagesKnowTheirSourceLines() throws {
        let document = try PMDDocument(source: Data(contentsOf: samples.appendingPathComponent("article.pmd")))
        XCTAssertEqual(document.pageLines.count, document.info.pages)
        XCTAssertEqual(document.pageLines.first??.lowerBound, 6)
        // Ranges follow each other without gaps or overlaps.
        let ranges = document.pageLines.compactMap { $0 }
        for (a, b) in zip(ranges, ranges.dropFirst()) {
            XCTAssertEqual(a.upperBound + 1, b.lowerBound)
        }
    }

    func testAssetDataIsFoldedInTheSource() throws {
        let text = try String(contentsOf: samples.appendingPathComponent("article.pmd"), encoding: .utf8)
        let lines = SourceLine.make(text)
        let folds = lines.filter { if case .fold = $0.kind { true } else { false } }
        XCTAssertFalse(folds.isEmpty)
        XCTAssertLessThan(lines.count, text.components(separatedBy: "\n").count / 2)
        XCTAssertEqual(lines.first?.number, 1)
        XCTAssertEqual(lines.first?.kind, .marker)
        if case .fold(let count, let what) = folds[0].kind {
            XCTAssertGreaterThan(count, 10)
            XCTAssertEqual(what, "font data")
        }
    }

    @MainActor
    func testLiveReloadPicksUpAChangedFile() async throws {
        let original = try Data(contentsOf: samples.appendingPathComponent("article.pmd"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("reload-\(UUID().uuidString).pmd")
        try original.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let model = DocumentModel(document: try PMDDocument(source: original), url: url)
        model.watch(url)
        let changed = Data(String(decoding: original, as: UTF8.self)
            .replacingOccurrences(of: "title: A page that does not move", with: "title: A page that moved").utf8)
        // Write the way editors do: a new file put in place of the old one.
        try changed.write(to: url, options: .atomic)

        for _ in 0..<40 where model.generation == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(model.generation, 1)
        XCTAssertEqual(model.document.info.title, "A page that moved")
        model.stopWatching()
    }

    func testSourceLinesWrapWithAHangingIndent() {
        XCTAssertEqual(SourceView.wrap("short", columns: 40, indent: 2), ["short"])
        let parts = SourceView.wrap("the quick brown fox jumps over the lazy dog", columns: 16, indent: 2)
        XCTAssertEqual(parts, ["the quick brown", "fox jumps over", "the lazy dog"])
        XCTAssertTrue(parts.dropFirst().allSatisfy { $0.count <= 14 })
        XCTAssertEqual(SourceView.wrap(String(repeating: "x", count: 30), columns: 12, indent: 2),
                       ["xxxxxxxxxxxx", "xxxxxxxxxx", "xxxxxxxx"])
    }

    #if os(macOS)
    /// Draws the window offscreen for each view mode and saves PNGs, so the
    /// layout can be looked at without screen access.
    @MainActor
    func testRenderViewModes() throws {
        let url = samples.appendingPathComponent("article.pmd")
        let document = try PMDDocument(source: Data(contentsOf: url))
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] ?? NSTemporaryDirectory())
        for mode in ViewMode.allCases {
            let view = NavigationStack {
                ViewerView(document: document, fileURL: url, mode: mode)
                    .environmentObject(AppSettings())
            }
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 760),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.contentView = host
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(1.0))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: out.appendingPathComponent("viewer-\(mode.rawValue).png"))
        }
    }
    #endif
}

final class EngineVersionTests: XCTestCase {
    func testFormatVersionComesFromTheFile() {
        XCTAssertEqual(PMDEngine.formatVersion(Data("%PMD-0.1\n%PMD:meta\n".utf8)), "0.1")
        XCTAssertEqual(PMDEngine.formatVersion(Data("%PMD-0.2\n".utf8)), "0.2")
        XCTAssertNil(PMDEngine.formatVersion(Data("# Markdown\n".utf8)))
    }

    func testEngineRevisionIsACommit() {
        XCTAssertEqual(PMDEngine.engineRevision.count, 40)
    }
}
