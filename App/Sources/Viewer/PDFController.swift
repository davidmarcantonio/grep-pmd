import Combine
import PDFKit
import SwiftUI

/// A heading of the document, for the sidebar.
struct OutlineEntry: Identifiable, Hashable {
    let id: Int
    let title: String
    let depth: Int
    let pageIndex: Int
}

/// Owns the PDFKit view of one document: page tracking, zoom and search.
@MainActor
final class PDFController: ObservableObject {
    let pdfView = DeskPDFView()
    private(set) var document: PDFDocument?

    @Published private(set) var pageIndex = 0
    @Published private(set) var pageCount = 0
    @Published private(set) var matches: [PDFSelection] = []
    @Published private(set) var matchIndex = 0
    @Published private(set) var outline: [OutlineEntry] = []

    /// The source lines of each page, for the tabs drawn on the pages.
    var pageLines: [ClosedRange<Int>?] = [] {
        didSet { overlays.pageLines = pageLines }
    }

    /// How the zoom follows the window: the whole page, the page width, or
    /// left where the person put it.
    enum Fit { case page, width, none }
    private var fit: Fit = .page

    private let overlays = LineTabOverlays()
    private var observers: [NSObjectProtocol] = []
    private var query = ""

    init() {
        // The fit is ours: PDFKit's own autoscale fits the width and would
        // fire scale changes that read as a person zooming.
        pdfView.autoScales = false
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.pageShadowsEnabled = true
        // Desk around and between the pages.
        #if os(macOS)
        pdfView.pageBreakMargins = NSEdgeInsets(top: Self.desk, left: Self.desk, bottom: Self.desk, right: Self.desk)
        #else
        pdfView.pageBreakMargins = UIEdgeInsets(top: Self.desk, left: Self.desk, bottom: Self.desk, right: Self.desk)
        #endif
        pdfView.backgroundColor = Palette.deskPlatform
        pdfView.pageOverlayViewProvider = overlays
        pdfView.onPinch = { [weak self] in self?.fit = .none }
        observers.append(NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged, object: pdfView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePage() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: .PDFViewScaleChanged, object: pdfView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scaleChanged() }
        })
    }

    /// The desk left showing on every side of a page, in points.
    static let desk: CGFloat = 24

    /// A pinch (see DeskPDFView) or a zoom command leaves the fit; PDFKit's
    /// own scale changes while it lays out don't.
    private func scaleChanged() {
        objectWillChange.send()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Shows new pages. On a reload the page in view and the zoom stay put.
    func load(_ data: Data, settings: AppSettings) {
        guard let document = PDFDocument(data: data) else { return }
        let first = self.document == nil
        let keepPage = pageIndex
        let keepScale = pdfView.scaleFactor
        self.document = document
        pdfView.document = document
        if first {
            apply(settings)
        } else {
            if fit == .none { pdfView.autoScales = false; pdfView.scaleFactor = keepScale } else { refit() }
            go(toPage: min(keepPage, document.pageCount - 1))
        }
        pageCount = document.pageCount
        outline = Self.outline(of: document)
        updatePage()
        if !query.isEmpty { search(query) }
    }

    func apply(_ settings: AppSettings) {
        switch settings.pageLayout {
        case .continuous: pdfView.displayMode = .singlePageContinuous
        case .single: pdfView.displayMode = .singlePage
        case .twoUp: pdfView.displayMode = .twoUpContinuous
        }
        switch settings.startZoom {
        case .wholePage: fit = .page
        case .fitWidth: fit = .width
        case .actualSize:
            fit = .none
            pdfView.autoScales = false
            pdfView.scaleFactor = 1
        }
        refit()
    }

    /// Keeps the chosen fit when the view changes size.
    func refit() {
        switch fit {
        case .none: return
        case .width, .page:
            // Runs again from the view's geometry change once it has its real size.
            guard let page = pdfView.currentPage ?? document?.page(at: 0) else { return }
            let box = page.bounds(for: pdfView.displayBox)
            let size = pdfView.bounds.size
            guard box.width > 0, box.height > 0, size.width > 2 * Self.desk, size.height > 2 * Self.desk else { return }
            // Where scroll bars always show, the vertical one takes width.
            #if os(macOS)
            let scroller = NSScroller.preferredScrollerStyle == .legacy
                ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
            #else
            let scroller: CGFloat = 0
            #endif
            // PDFKit pads the document a little past the margins; 8 more keeps
            // a horizontal scroll bar from showing.
            let across = (size.width - 2 * Self.desk - scroller - 8) / box.width
            let down = (size.height - 2 * Self.desk) / box.height
            let scale = max(fit == .page ? min(across, down) : across, pdfView.minScaleFactor)
            pdfView.autoScales = false
            pdfView.scaleFactor = scale
            // The whole page is meant to be in view, so show it from its top.
            if fit == .page, pdfView.displayMode == .singlePageContinuous {
                show(page, deskAbove: Self.desk)
            }
            #if os(macOS)
            // A scroll bar only where the pages don't fit.
            pdfView.subviews.compactMap { $0 as? NSScrollView }.forEach { $0.autohidesScrollers = true }
            #endif
        }
        objectWillChange.send()
    }

    /// Scrolls so the page's top sits that far below the top of the view.
    /// PDFKit's own `go(to:)` puts it flush against the edge.
    private func show(_ page: PDFPage, deskAbove: CGFloat) {
        #if os(macOS)
        pdfView.layoutDocumentView()
        guard let scroll = pdfView.subviews.compactMap({ $0 as? NSScrollView }).first,
              let documentView = scroll.documentView else { return pdfView.go(to: page) }
        let onView = pdfView.convert(page.bounds(for: pdfView.displayBox), from: page)
        let onDocument = documentView.convert(onView, from: pdfView)
        let clip = scroll.contentView
        var origin = clip.bounds.origin
        origin.y = documentView.isFlipped
            ? onDocument.minY - deskAbove
            : onDocument.maxY + deskAbove - clip.bounds.height
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
        #else
        pdfView.go(to: page)
        #endif
    }

    private func updatePage() {
        guard let document, let page = pdfView.currentPage else { return }
        pageIndex = document.index(for: page)
    }

    private static func outline(of document: PDFDocument) -> [OutlineEntry] {
        var entries: [OutlineEntry] = []
        func walk(_ item: PDFOutline, depth: Int) {
            for index in 0..<item.numberOfChildren {
                guard let child = item.child(at: index) else { continue }
                if let page = child.destination?.page {
                    entries.append(OutlineEntry(
                        id: entries.count,
                        title: child.label ?? "Untitled",
                        depth: depth,
                        pageIndex: document.index(for: page)
                    ))
                }
                walk(child, depth: depth + 1)
            }
        }
        if let root = document.outlineRoot { walk(root, depth: 0) }
        return entries
    }

    /// A small picture of a page, for the sidebar.
    func thumbnail(of index: Int, size: CGSize) -> Image? {
        guard let page = document?.page(at: index) else { return nil }
        let picture = page.thumbnail(of: size, for: .mediaBox)
        #if os(macOS)
        return Image(nsImage: picture)
        #else
        return Image(uiImage: picture)
        #endif
    }

    /// Where a page's first heading is, or its label, for the sidebar.
    func title(of index: Int, label: String?) -> String {
        outline.first(where: { $0.pageIndex == index })?.title ?? "Page \(label ?? String(index + 1))"
    }

    // MARK: Navigation and zoom

    func go(toPage index: Int) {
        guard let page = document?.page(at: index) else { return }
        pdfView.go(to: page)
    }

    func go(to entry: OutlineEntry) { go(toPage: entry.pageIndex) }

    var canGoBack: Bool { pageIndex > 0 }
    var canGoForward: Bool { pageIndex + 1 < pageCount }
    func previousPage() { go(toPage: pageIndex - 1) }
    func nextPage() { go(toPage: pageIndex + 1) }

    func zoomIn() { fit = .none; pdfView.autoScales = false; pdfView.zoomIn(nil); objectWillChange.send() }
    func zoomOut() { fit = .none; pdfView.autoScales = false; pdfView.zoomOut(nil); objectWillChange.send() }
    func zoomToFit() { fit = .page; refit() }
    func zoomToWidth() { fit = .width; refit() }
    func actualSize() { fit = .none; pdfView.autoScales = false; pdfView.scaleFactor = 1; objectWillChange.send() }

    /// A zoom from the status bar's menu; nil fits the whole page.
    func setZoom(percent: Int?) {
        guard let percent else { return zoomToFit() }
        fit = .none
        pdfView.autoScales = false
        pdfView.scaleFactor = CGFloat(percent) / 100
        objectWillChange.send()
    }

    var zoomPercent: Int { Int((pdfView.scaleFactor * 100).rounded()) }

    // MARK: Search

    func search(_ text: String) {
        query = text.trimmingCharacters(in: .whitespacesAndNewlines)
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

    func showMatch(at index: Int) {
        guard matches.indices.contains(index) else { return }
        matchIndex = index
        showMatch()
    }

    private func showMatch() {
        guard matches.indices.contains(matchIndex) else { return }
        let match = matches[matchIndex]
        pdfView.setCurrentSelection(match, animate: false)
        pdfView.go(to: match)
    }

    /// Where each match is in the whole document, from 0 at the top of the
    /// first page to 1 at the foot of the last, for the match rail.
    var matchPositions: [Double] {
        guard let document, pageCount > 0 else { return [] }
        return matches.compactMap { match in
            guard let page = match.pages.first else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let box = match.bounds(for: page)
            let down = bounds.height > 0 ? 1 - (box.midY - bounds.minY) / bounds.height : 0
            return (Double(document.index(for: page)) + Double(down)) / Double(pageCount)
        }
    }

    /// Pages that have a match, for the sidebar.
    var pagesWithMatches: Set<Int> {
        guard let document else { return [] }
        return Set(matches.compactMap { $0.pages.first.map(document.index(for:)) })
    }
}

/// PDFKit's view, telling a person's pinch apart from its own scale changes.
final class DeskPDFView: PDFView {
    var onPinch: (() -> Void)?

    #if os(macOS)
    override func magnify(with event: NSEvent) {
        onPinch?()
        super.magnify(with: event)
    }

    override func smartMagnify(with event: NSEvent) {
        onPinch?()
        super.smartMagnify(with: event)
    }
    #else
    private weak var watchedScrollView: UIScrollView?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        watchPinch()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        watchPinch()
    }

    /// PDFKit zooms with its own scroll view; listen to that scroll view's
    /// pinch and double tap, so a window resize afterwards keeps the zoom.
    private func watchPinch() {
        guard watchedScrollView == nil, let scrollView = firstScrollView(in: self) else { return }
        watchedScrollView = scrollView
        scrollView.pinchGestureRecognizer?.addTarget(self, action: #selector(pinched(_:)))
        for recognizer in scrollView.gestureRecognizers ?? [] {
            if let tap = recognizer as? UITapGestureRecognizer, tap.numberOfTapsRequired == 2 {
                tap.addTarget(self, action: #selector(pinched(_:)))
            }
        }
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        for sub in view.subviews {
            if let scroll = sub as? UIScrollView { return scroll }
            if let found = firstScrollView(in: sub) { return found }
        }
        return nil
    }

    @objc private func pinched(_ recognizer: UIGestureRecognizer) {
        if recognizer.state == .began || recognizer.state == .ended { onPinch?() }
    }
    #endif
}
