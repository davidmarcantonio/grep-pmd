import SwiftUI

/// One open document. Page view shows the pages on the drafting desk; Source
/// shows the file as text; Split shows both, kept in step.
struct ViewerView: View {
    let fileURL: URL?
    /// The copy the system read. Live reload keeps its own copy in `model`.
    private let systemDocument: PMDDocument

    @EnvironmentObject private var settings: AppSettings
    @StateObject private var model: DocumentModel
    @StateObject private var controller = PDFController()
    @SceneStorage("viewMode") private var storedMode: ViewMode = .page
    @State private var query = ""
    @State private var showsCheck = false
    @State private var showsStatusCheck = false
    @State private var exporting = false
    @State private var showsPageSheet = false
    @State private var sourceFocus: Int?
    /// When a click in the source moved the pages, the source stays put.
    @State private var pageMovedBySource = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var compact: Bool { sizeClass == .compact }
    #else
    private let compact = false
    #endif

    init(document: PMDDocument, fileURL: URL?, mode: ViewMode = .page) {
        self.fileURL = fileURL
        _storedMode = SceneStorage(wrappedValue: mode, "viewMode")
        self.systemDocument = document
        _model = StateObject(wrappedValue: DocumentModel(document: document, url: fileURL))
    }

    private var document: PMDDocument { model.document }

    /// The mode in use: Split falls back to Page where it doesn't fit.
    private var mode: ViewMode {
        get { compact && storedMode == .split ? .page : storedMode }
    }

    private var modeBinding: Binding<ViewMode> {
        Binding(get: { mode }, set: { storedMode = $0 })
    }

    private var name: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? document.info.title ?? "Untitled"
    }

    private var currentLines: ClosedRange<Int>? {
        document.pageLines[safe: controller.pageIndex] ?? nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if settings.showsThumbnails && !compact && document.pdf != nil && mode != .source {
                    PageSidebar(controller: controller, document: document)
                        .frame(width: 210)
                    Divider()
                }
                content
            }
            if !compact {
                StatusBar(
                    document: document,
                    pageIndex: controller.pageIndex,
                    pageCount: document.pdf == nil ? 0 : controller.pageCount,
                    zoom: document.pdf == nil || mode == .source ? nil : controller.zoomPercent,
                    reloadError: model.reloadError,
                    showsCheck: $showsStatusCheck
                ) {
                    CheckPanel(document: document, fileURL: fileURL, onSelectLine: showLine)
                }
            }
        }
        .navigationTitle(name)
        .toolbar { toolbar }
        .searchable(text: $query, placement: .toolbar, prompt: "Search")
        .modifier(SearchAsButton())
        .onSubmit(of: .search) { controller.nextMatch() }
        .onChange(of: query) { controller.search(query) }
        .focusedSceneValue(\.viewMode, modeBinding)
        .onAppear {
            showPages()
            model.watch(fileURL)
        }
        .onDisappear { model.stopWatching() }
        .onChange(of: model.generation) { showPages() }
        .onChange(of: systemDocument.source) { model.replace(with: systemDocument) }
        .onChange(of: fileURL) { model.watch(fileURL) }
        .onChange(of: settings.pageLayout) { controller.apply(settings) }
        .onChange(of: controller.pageIndex) {
            if pageMovedBySource {
                pageMovedBySource = false
            } else if mode == .split {
                sourceFocus = currentLines?.lowerBound
            }
        }
        .fileExporter(
            isPresented: $exporting,
            document: document.pdf.map(PDFFile.init),
            contentType: .pdf,
            defaultFilename: name
        ) { _ in }
        .sheet(isPresented: $showsPageSheet) { pageSheet }
        .sheet(isPresented: compact ? $showsStatusCheck : .constant(false)) {
            NavigationStack {
                CheckPanel(document: document, fileURL: fileURL, onSelectLine: showLine)
                    .navigationTitle("Document Check")
                    .toolbar { Button("Done") { showsStatusCheck = false } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func showPages() {
        controller.pageLines = document.pageLines
        if let pdf = document.pdf { controller.load(pdf, settings: settings) }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .page:
            pages
        case .source:
            source
        case .split:
            #if os(macOS)
            HSplitView {
                source.frame(minWidth: 280, idealWidth: 420)
                pages.frame(minWidth: 320)
            }
            #else
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    source.frame(width: max(280, proxy.size.width * 0.42))
                    Divider()
                    pages
                }
            }
            #endif
        }
    }

    private var hasFindings: Bool {
        !document.info.valid || document.renderError != nil || !document.info.warnings.isEmpty
    }

    @ViewBuilder
    private var pages: some View {
        if document.pdf != nil {
            PDFKitView(controller: controller)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                    DispatchQueue.main.async { controller.refit() }
                }
                .overlay(alignment: .trailing) {
                    MatchRail(
                        matches: controller.matchPositions,
                        current: controller.matchIndex,
                        problems: problemPositions,
                        onSelect: controller.showMatch(at:)
                    )
                    .padding(.trailing, 4)
                }
                .overlay(alignment: .bottom) {
                    if !query.isEmpty {
                        SearchBar(controller: controller, query: query)
                            .padding(.bottom, 16)
                    }
                }
                .background(Palette.canvas)
        } else {
            ProblemView(document: document, onSelectLine: showLine)
        }
    }

    private var source: some View {
        SourceView(
            lines: model.sourceLines,
            pageLines: document.pdf == nil ? nil : currentLines,
            problems: problemLines,
            query: query,
            focus: $sourceFocus,
            onSelect: selectSourceLine,
            wraps: compact
        )
    }

    private var problemLines: [Int: Bool] {
        Dictionary(
            document.info.problems.filter { $0.line > 0 }.map { ($0.line, $0.warning) },
            uniquingKeysWith: { $0 && $1 }
        )
    }

    /// Warnings in a file that has pages, placed at the page their line is on.
    private var problemPositions: [(position: Double, warning: Bool)] {
        let count = document.pageLines.count
        guard count > 0 else { return [] }
        return document.info.problems.compactMap { problem in
            guard let page = page(containing: problem.line) else { return nil }
            return (Double(page) / Double(count), problem.warning)
        }
    }

    private func page(containing line: Int) -> Int? {
        document.pageLines.firstIndex { $0?.contains(line) == true }
    }

    /// A click on a source line shows the page it is on.
    private func selectSourceLine(_ line: Int) {
        guard let index = page(containing: line), index != controller.pageIndex else { return }
        pageMovedBySource = true
        controller.go(toPage: index)
    }

    /// Shows a line in the source, for a problem.
    private func showLine(_ line: Int) {
        showsCheck = false
        showsStatusCheck = false
        if mode == .page { storedMode = compact ? .source : .split }
        sourceFocus = line
        if let index = page(containing: line) {
            pageMovedBySource = true
            controller.go(toPage: index)
        }
    }

    private var pageSheet: some View {
        NavigationStack {
            PageSidebar(controller: controller, document: document) { _ in showsPageSheet = false }
                .navigationTitle("Pages")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showsPageSheet = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                if compact { showsPageSheet = true } else { settings.showsThumbnails.toggle() }
            } label: {
                Label("Pages", systemImage: "sidebar.left")
            }
            .help("Show or hide the pages sidebar")
            .disabled(document.pdf == nil || mode == .source)
        }

        #if os(iOS)
        if compact {
            // iPhone: the document's title menu takes the middle of the bar,
            // so Page and Source are one button that switches between them.
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    storedMode = mode == .source ? .page : .source
                } label: {
                    if mode == .source {
                        Label("Show Pages", systemImage: "doc.richtext")
                    } else {
                        Label("Show Source", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
            }
        } else {
            ToolbarItem(placement: .principal) {
                ViewModePicker(mode: modeBinding, compact: false)
                    .frame(width: 260)
            }
        }
        #else
        ToolbarItem(placement: .principal) {
            ViewModePicker(mode: modeBinding, compact: false)
                .frame(width: 210)
        }

        ToolbarItem {
            ControlGroup {
                Button { controller.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                    .keyboardShortcut("-")
                Button { controller.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                    .keyboardShortcut("=")
                Button { controller.zoomToFit() } label: { Label("Whole Page", systemImage: "arrow.down.right.and.arrow.up.left") }
                    .keyboardShortcut("0")
            }
            .disabled(document.pdf == nil || mode == .source)
            .help("Zoom")
        }
        #endif

        // The status bar (on iPhone, the share menu) already says when a file
        // checks out, so the toolbar only speaks up about problems.
        if hasFindings {
        ToolbarItem {
            Button { showsCheck = true } label: {
                CheckBadge(info: document.info, renderError: document.renderError)
            }
            .help("Document check")
            .popover(isPresented: $showsCheck) {
                CheckPanel(document: document, fileURL: fileURL, onSelectLine: showLine)
            }
        }
        }

        ToolbarItem {
            Menu {
                if let pdf = document.pdf {
                    ShareLink(item: ExportedPDF(data: pdf, name: name + ".pdf"),
                              preview: SharePreview(name, image: Image(systemName: "doc.richtext"))) {
                        Label("Share as PDF", systemImage: "square.and.arrow.up")
                    }
                    Button { exporting = true } label: {
                        Label("Export as PDF…", systemImage: "arrow.down.doc")
                    }
                }
                if let fileURL {
                    ShareLink(item: fileURL) {
                        Label("Share PMD File", systemImage: "doc.text")
                    }
                }
                if compact {
                    // iPhone has no status bar, so the check lives here when it is clean.
                    Divider()
                    Button { showsStatusCheck = true } label: {
                        Label("Document Check", systemImage: "checkmark.seal")
                    }
                }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share or export")
        }
    }
}

/// Match count and arrows, floating over the pages while searching.
private struct SearchBar: View {
    @ObservedObject var controller: PDFController
    let query: String

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.callout)
                .monospacedDigit()
                .padding(.horizontal, 10)
            Button { controller.previousMatch() } label: { Image(systemName: "chevron.up") }
                .accessibilityLabel("Previous match")
            Button { controller.nextMatch() } label: { Image(systemName: "chevron.down") }
                .accessibilityLabel("Next match")
        }
        .buttonStyle(.borderless)
        .disabled(controller.matches.isEmpty)
        .padding(.horizontal, 8)
        .frame(minHeight: 36)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    private var label: String {
        if controller.matches.isEmpty { return "No matches for “\(query)”" }
        return "\(controller.matchIndex + 1) of \(controller.matches.count)"
    }
}

/// On iPhone the search field would take the whole bottom bar and hide the
/// Page / Source control, so it shrinks to a button there (iOS 26 and later).
private struct SearchAsButton: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26, *) {
            content.searchToolbarBehavior(.minimize)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
