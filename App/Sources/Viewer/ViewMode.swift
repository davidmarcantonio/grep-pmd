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
