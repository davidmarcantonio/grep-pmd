import SwiftUI

/// One open document: thumbnails, pages, and a toolbar in the manner of Preview.
struct ViewerView: View {
    let document: PMDDocument
    let fileURL: URL?

    @EnvironmentObject private var settings: AppSettings
    @StateObject private var controller = PDFController()
    @State private var query = ""
    @State private var showsCheck = false
    @State private var exporting = false
    @State private var showsThumbnailSheet = false

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var compact: Bool { sizeClass == .compact }
    #else
    private let compact = false
    #endif

    private var name: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? document.info.title ?? "Untitled"
    }

    var body: some View {
        Group {
            if let pdf = document.pdf {
                pages
                    .onAppear { controller.load(pdf, settings: settings) }
                    .onChange(of: settings.pageLayout) { controller.apply(settings) }
            } else {
                ProblemView(document: document)
            }
        }
        .navigationTitle(name)
        #if os(macOS)
        .navigationSubtitle(subtitle)
        #endif
        .toolbar { toolbar }
        .searchable(text: $query, placement: .toolbar, prompt: "Search")
        .onSubmit(of: .search) { controller.nextMatch() }
        .onChange(of: query) { controller.search(query) }
        .fileExporter(
            isPresented: $exporting,
            document: document.pdf.map(PDFFile.init),
            contentType: .pdf,
            defaultFilename: name
        ) { _ in }
    }

    private var subtitle: String {
        var parts: [String] = []
        if controller.pageCount > 0 {
            parts.append("Page \(controller.pageIndex + 1) of \(controller.pageCount)")
        }
        parts.append("PMD 0.1")
        return parts.joined(separator: " · ")
    }

    private var pages: some View {
        HStack(spacing: 0) {
            if settings.showsThumbnails && !compact && controller.pageCount > 1 {
                ThumbnailColumn(controller: controller)
                    .frame(width: 150)
                Divider()
            }
            PDFKitView(controller: controller)
                .overlay(alignment: .bottom) {
                    if !controller.matches.isEmpty || !query.isEmpty {
                        SearchBar(controller: controller, query: query)
                            .padding(.bottom, 16)
                    }
                }
        }
        .background(Palette.canvas)
        .sheet(isPresented: $showsThumbnailSheet) {
            NavigationStack {
                ThumbnailColumn(controller: controller)
                    .navigationTitle("Pages")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsThumbnailSheet = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                if compact { showsThumbnailSheet = true } else { settings.showsThumbnails.toggle() }
            } label: {
                Label("Thumbnails", systemImage: compact ? "square.grid.2x2" : "sidebar.left")
            }
            .help("Show or hide page thumbnails")
            .disabled(document.pdf == nil)
        }

        #if os(macOS)
        ToolbarItem {
            ControlGroup {
                Button { controller.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                    .keyboardShortcut("-")
                Button { controller.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                    .keyboardShortcut("=")
            }
            .disabled(document.pdf == nil)
            .help("Zoom")
        }
        #endif

        ToolbarItem {
            Button { showsCheck = true } label: {
                CheckBadge(info: document.info, renderError: document.renderError)
            }
            .help("Document check")
            .popover(isPresented: $showsCheck) {
                CheckPanel(document: document, fileURL: fileURL)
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
