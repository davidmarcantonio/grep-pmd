import SwiftUI

/// How a document window shows the file: its pages, its source, or both.
enum ViewMode: String, CaseIterable, Identifiable {
    case page, split, source

    var id: String { rawValue }

    var title: String {
        switch self {
        case .page: "Page"
        case .split: "Split"
        case .source: "Source"
        }
    }

    var shortcut: KeyEquivalent {
        switch self {
        case .page: "1"
        case .split: "2"
        case .source: "3"
        }
    }

    /// The modes that fit the window. Split needs room for two panes, so a
    /// compact width (an iPhone, or a narrow iPad window) has Page and Source.
    static func available(compact: Bool) -> [ViewMode] {
        compact ? [.page, .source] : allCases
    }
}

/// The front window's view mode, for the View menu.
struct ViewModeKey: FocusedValueKey {
    typealias Value = Binding<ViewMode>
}

extension FocusedValues {
    var viewMode: Binding<ViewMode>? {
        get { self[ViewModeKey.self] }
        set { self[ViewModeKey.self] = newValue }
    }
}

/// The front window's Export as PDF, for the File menu.
struct ExportPDFKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var exportPDF: (() -> Void)? {
        get { self[ExportPDFKey.self] }
        set { self[ExportPDFKey.self] = newValue }
    }
}

/// View ▸ Page, Split and Source, with Command-1, 2 and 3. Apple asks for
/// every toolbar item to have a menu command too.
struct ViewModeCommands: Commands {
    @FocusedBinding(\.viewMode) private var mode

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            ForEach(ViewMode.allCases) { item in
                Toggle(item.title, isOn: Binding(
                    get: { mode == item },
                    set: { if $0 { mode = item } }
                ))
                .keyboardShortcut(item.shortcut, modifiers: .command)
                .disabled(mode == nil)
            }
            Divider()
        }
    }
}

/// The menus a Mac user looks in before the toolbar: View for zoom, Go for
/// pages, File for export. The shortcuts are the ones Mac readers share.
struct DocumentCommands: Commands {
    @FocusedObject private var controller: PDFController?
    @FocusedValue(\.viewMode) private var mode
    @FocusedValue(\.exportPDF) private var exportPDF

    private var hasPages: Bool {
        (controller?.pageCount ?? 0) > 0 && mode?.wrappedValue != .source
    }

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Export as PDF…") { exportPDF?() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(exportPDF == nil)
        }

        CommandGroup(before: .toolbar) {
            Button("Actual Size") { controller?.actualSize() }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!hasPages)
            Button("Zoom In") { controller?.zoomIn() }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(!hasPages)
            Button("Zoom Out") { controller?.zoomOut() }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!hasPages)
            Button("Zoom to Fit") { controller?.zoomToFit() }
                .keyboardShortcut("9", modifiers: .command)
                .disabled(!hasPages)
            Button("Zoom to Width") { controller?.zoomToWidth() }
                .disabled(!hasPages)
            Divider()
        }

        CommandMenu("Go") {
            Button("Previous Page") { controller?.previousPage() }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                .disabled(!hasPages || controller?.canGoBack != true)
            Button("Next Page") { controller?.nextPage() }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                .disabled(!hasPages || controller?.canGoForward != true)
            Divider()
            Button("First Page") { controller?.go(toPage: 0) }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(!hasPages || controller?.canGoBack != true)
            Button("Last Page") { controller.map { $0.go(toPage: $0.pageCount - 1) } }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(!hasPages || controller?.canGoForward != true)
        }
    }
}

/// The segmented control that switches modes.
struct ViewModePicker: View {
    @Binding var mode: ViewMode
    let compact: Bool

    var body: some View {
        Picker("View", selection: $mode) {
            ForEach(ViewMode.available(compact: compact)) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .help("Show the pages, the source, or both")
    }
}
