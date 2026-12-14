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
        root
        #if os(iOS)
        .navigationTitle(name)
        #endif
        .toolbar(id: "viewer") { toolbar }
        .searchable(text: $query, placement: .toolbar, prompt: "Search")
        .modifier(SearchAsButton())
        .onSubmit(of: .search) { controller.nextMatch() }
        .onChange(of: query) { controller.search(query) }
        .focusedSceneValue(\.viewMode, modeBinding)
        .focusedSceneObject(controller)
        .focusedSceneValue(\.exportPDF, document.pdf == nil ? nil : { exporting = true })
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

    // MARK: Layout

    /// On the Mac the pages list is a real sidebar: full height, in the
    /// system material, with the system's own show and hide control. The
    /// window title and proxy icon come from the document, as in any Mac
    /// document app.
    @ViewBuilder
    private var root: some View {
        #if os(macOS)
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            PageSidebar(controller: controller, document: document, onSelectPage: sidebarSelected)
                .frame(minWidth: 230, idealWidth: 230)
                // AppKit opens a new split view at the column's minimum, so
                // the minimum is the width it should open at.
                .navigationSplitViewColumnWidth(min: 230, ideal: 230, max: 340)
                // The system's own toggle can't live in a customizable
                // toolbar shared by several windows: AppKit inserts it twice
                // and throws when a second document opens. The toolbar has
                // its own "sidebar" item instead; View > Show Sidebar still
                // comes from SidebarCommands.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(spacing: 0) {
                content
                statusBar
            }
            // The panes run under the toolbar, each tinting it its own
            // colour; in Split that showed as a seam. One strip of bar
            // material, as tall as the toolbar, makes it one surface.
            .overlay(alignment: .top) {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(.bar)
                        .frame(height: proxy.safeAreaInsets.top)
                        .offset(y: -proxy.safeAreaInsets.top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        #else
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if settings.showsThumbnails && !compact && document.pdf != nil && mode != .source {
                    PageSidebar(controller: controller, document: document, onSelectPage: sidebarSelected)
                        .frame(width: 210)
                    Divider()
                }
                content
            }
            if !compact { statusBar }
        }
        #endif
    }

    #if os(macOS)
    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { settings.showsThumbnails && document.pdf != nil ? .all : .detailOnly },
            set: { settings.showsThumbnails = $0 != .detailOnly }
        )
    }
    #endif

    private var statusBar: some View {
        StatusBar(
            document: document,
            pageIndex: controller.pageIndex,
            pageCount: document.pdf == nil ? 0 : controller.pageCount,
            zoom: document.pdf == nil || mode == .source ? nil : controller.zoomPercent,
            reloadError: model.reloadError,
            showsCheck: $showsStatusCheck,
            onZoom: { controller.setZoom(percent: $0) }
        ) {
            CheckPanel(document: document, fileURL: fileURL, onSelectLine: showLine)
        }
    }

    /// In Source view a page in the sidebar scrolls the source to its lines.
    private func sidebarSelected(_ index: Int) {
        if mode == .source, let lines = document.pageLines[safe: index] ?? nil {
            sourceFocus = lines.lowerBound
        }
        if compact { showsPageSheet = false }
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
            source(followsPage: false)
        case .split:
            #if os(macOS)
            HSplitView {
                source(followsPage: true).frame(minWidth: 280, idealWidth: 420)
                pages.frame(minWidth: 320)
            }
            #else
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    source(followsPage: true).frame(width: max(280, proxy.size.width * 0.42))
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

    private func source(followsPage: Bool) -> some View {
        SourceView(
            lines: model.sourceLines,
            pageLines: document.pdf == nil ? nil : currentLines,
            problems: problemLines,
            query: query,
            followsPage: followsPage,
            focus: $sourceFocus,
            onSelect: selectSourceLine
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
            PageSidebar(controller: controller, document: document, onSelectPage: sidebarSelected)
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

    /// Every item has an id, so on the Mac the toolbar can be customised
    /// from its context menu, and every item has a menu command too.
    @ToolbarContentBuilder
    private var toolbar: some CustomizableToolbarContent {
        #if os(iOS)
        ToolbarItem(id: "pages", placement: .navigation) {
            Button {
                if compact { showsPageSheet = true } else { settings.showsThumbnails.toggle() }
            } label: {
                Label("Pages", systemImage: "sidebar.left")
            }
            .disabled(document.pdf == nil || mode == .source)
        }

        if compact {
            // iPhone: the document's title menu takes the middle of the bar,
            // so Page and Source are one button that switches between them.
            ToolbarItem(id: "mode", placement: .topBarTrailing) {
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
            ToolbarItem(id: "mode", placement: .principal) {
                ViewModePicker(mode: modeBinding, compact: false)
                    .frame(width: 260)
            }
        }
        #else
        ToolbarItem(id: "sidebar", placement: .navigation) {
            Button {
                withAnimation { settings.showsThumbnails.toggle() }
            } label: {
                Label("Sidebar", systemImage: "sidebar.left")
            }
            .disabled(document.pdf == nil)
            .help(settings.showsThumbnails ? "Hide Sidebar" : "Show Sidebar")
        }

        ToolbarItem(id: "mode", placement: .principal) {
            ViewModePicker(mode: modeBinding, compact: false)
        }

        ToolbarItem(id: "pageNav", placement: .automatic) {
            ControlGroup {
                Button { controller.previousPage() } label: { Label("Previous Page", systemImage: "chevron.up") }
                    .disabled(!controller.canGoBack)
                Button { controller.nextPage() } label: { Label("Next Page", systemImage: "chevron.down") }
                    .disabled(!controller.canGoForward)
            } label: {
                Label("Page", systemImage: "chevron.up.chevron.down")
            }
            .disabled(document.pdf == nil || mode == .source)
            .help("Previous or next page")
        }

        ToolbarItem(id: "zoom", placement: .automatic) {
            ControlGroup {
                Button { controller.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                Button { controller.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
            } label: {
                Label("Zoom", systemImage: "plus.magnifyingglass")
            }
            .disabled(document.pdf == nil || mode == .source)
            .help("Zoom")
        }
        // The status bar has the zoom; the toolbar item is there to add.
        .defaultCustomization(.hidden)
        #endif

        // The status bar (on iPhone, the share menu) already says when a file
        // checks out, so the toolbar only speaks up about problems.
        if hasFindings {
            ToolbarItem(id: "check", placement: .automatic) {
                Button { showsCheck = true } label: {
                    CheckBadge(info: document.info, renderError: document.renderError)
                }
                .help("Document check")
                .popover(isPresented: $showsCheck) {
                    CheckPanel(document: document, fileURL: fileURL, onSelectLine: showLine)
                }
            }
        }

        ToolbarItem(id: "share", placement: .automatic) {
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
