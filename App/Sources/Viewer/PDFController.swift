import Combine
import PDFKit
import SwiftUI

/// Owns the PDFKit view of one document: page tracking, zoom and search.
@MainActor
final class PDFController: ObservableObject {
    let pdfView = PDFView()
    private(set) var document: PDFDocument?

    @Published private(set) var pageIndex = 0
    @Published private(set) var pageCount = 0
    @Published private(set) var matches: [PDFSelection] = []
    @Published private(set) var matchIndex = 0

    private var observers: [NSObjectProtocol] = []

    init() {
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.pageShadowsEnabled = true
        pdfView.backgroundColor = Palette.canvasPlatform
        observers.append(NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged, object: pdfView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePage() }
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func load(_ data: Data, settings: AppSettings) {
        guard document == nil, let document = PDFDocument(data: data) else { return }
        self.document = document
        pdfView.document = document
        apply(settings)
        pageCount = document.pageCount
        updatePage()
    }

    func apply(_ settings: AppSettings) {
        switch settings.pageLayout {
        case .continuous: pdfView.displayMode = .singlePageContinuous
        case .single: pdfView.displayMode = .singlePage
        case .twoUp: pdfView.displayMode = .twoUpContinuous
        }
        switch settings.startZoom {
        case .fitWidth: pdfView.autoScales = true
        case .actualSize:
            pdfView.autoScales = false
            pdfView.scaleFactor = 1
        }
    }

    private func updatePage() {
        guard let document, let page = pdfView.currentPage else { return }
        pageIndex = document.index(for: page)
    }

    // MARK: Navigation and zoom

    func go(toPage index: Int) {
        guard let page = document?.page(at: index) else { return }
        pdfView.go(to: page)
    }

    var canGoBack: Bool { pageIndex > 0 }
    var canGoForward: Bool { pageIndex + 1 < pageCount }
    func previousPage() { go(toPage: pageIndex - 1) }
    func nextPage() { go(toPage: pageIndex + 1) }

    func zoomIn() { pdfView.autoScales = false; pdfView.zoomIn(nil); objectWillChange.send() }
    func zoomOut() { pdfView.autoScales = false; pdfView.zoomOut(nil); objectWillChange.send() }
    func zoomToFit() { pdfView.autoScales = true; objectWillChange.send() }
    func actualSize() { pdfView.autoScales = false; pdfView.scaleFactor = 1; objectWillChange.send() }

    var zoomPercent: Int { Int((pdfView.scaleFactor * 100).rounded()) }

    // MARK: Search

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let document, !query.isEmpty else {
            clearSearch()
            return
        }
        matches = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        matches.forEach { $0.color = Palette.matchPlatform }
        pdfView.highlightedSelections = matches
        matchIndex = 0
        showMatch()
    }

    func clearSearch() {
        matches = []
        matchIndex = 0
        pdfView.highlightedSelections = nil
        pdfView.clearSelection()
    }

    func nextMatch() {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex + 1) % matches.count
        showMatch()
    }

    func previousMatch() {
        guard !matches.isEmpty else { return }
        matchIndex = (matchIndex - 1 + matches.count) % matches.count
        showMatch()
    }

    private func showMatch() {
        guard matches.indices.contains(matchIndex) else { return }
        let match = matches[matchIndex]
        pdfView.setCurrentSelection(match, animate: false)
        pdfView.go(to: match)
    }
}
