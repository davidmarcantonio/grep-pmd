import PDFKit
import SwiftUI

#if os(macOS)
import AppKit
typealias PlatformFont = NSFont
typealias PlatformView = NSView
#else
import UIKit
typealias PlatformFont = UIFont
typealias PlatformView = UIView
#endif

// MARK: Line tabs

/// Gives each page a quiet label in its top-left margin with the lines of
/// the file the page was laid out from.
@MainActor
final class LineTabOverlays: NSObject, @preconcurrency PDFPageOverlayViewProvider {
    var pageLines: [ClosedRange<Int>?] = []

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> PlatformView? {
        guard let document = view.document else { return nil }
        let index = document.index(for: page)
        // Every page gets one, for the shadow; only pages with lines get a label.
        return LineTabView(lines: pageLines.indices.contains(index) ? pageLines[index] : nil)
    }
}

/// Draws one tab. It takes no clicks, so the page under it works as usual.
final class LineTabView: PlatformView {
    let lines: ClosedRange<Int>?

    init(lines: ClosedRange<Int>?) {
        self.lines = lines
        super.init(frame: .zero)
        // It draws on paper, which stays white in dark mode, so its colours
        // come from the light appearance.
        #if os(macOS)
        appearance = NSAppearance(named: .aqua)
        #else
        overrideUserInterfaceStyle = .light
        #endif
        #if os(iOS)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        contentMode = .redraw
        #endif
        if let lines {
            setAccessibilityLabel("Lines \(lines.lowerBound) to \(lines.upperBound) of the source")
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    #if os(macOS)
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// PDFKit's own page shadow doesn't show on current macOS, so the page
    /// view under this overlay gets a soft one: the page lifts off the desk.
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        guard let page = superview, page.shadow == nil else { return }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = CGSize(width: 0, height: -2)
        page.wantsLayer = true
        page.superview?.clipsToBounds = false
        page.shadow = shadow
    }
    override func draw(_ dirtyRect: NSRect) { drawTab() }
    private func setAccessibilityLabel(_ label: String) {
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        super.setAccessibilityLabel(label)
    }
    #else
    override func draw(_ rect: CGRect) { drawTab() }
    private func setAccessibilityLabel(_ label: String) {
        isAccessibilityElement = true
        accessibilityLabel = label
    }
    #endif

    /// One line, "L21–59", small (11pt) and grey on a faint accent tint, inside the
    /// page's top-left margin. Drawn in view points, so it reads the same at
    /// any zoom.
    private func drawTab() {
        guard let lines else { return }
        let text = "L\(lines.lowerBound)–\(lines.upperBound)"
        let font = PlatformFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        #if os(macOS)
        let ink = NSColor.secondaryLabelColor
        let tint = NSColor.controlAccentColor.withAlphaComponent(0.12)
        #else
        let ink = UIColor.secondaryLabel
        let tint = UIColor.tintColor.withAlphaComponent(0.12)
        #endif
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        let label = NSAttributedString(string: text, attributes: attributes)
        let size = label.size()
        let tab = CGRect(x: 12, y: 8, width: ceil(size.width) + 10, height: ceil(size.height) + 4)
        tint.setFill()
        #if os(macOS)
        NSBezierPath(roundedRect: tab, xRadius: 4, yRadius: 4).fill()
        #else
        UIBezierPath(roundedRect: tab, cornerRadius: 4).fill()
        #endif
        label.draw(at: CGPoint(x: tab.minX + 5, y: tab.minY + 2))
    }
}

// MARK: Match rail

/// A thin rail along the trailing edge of the pages, with a mark for every
/// search hit and problem in the file, wherever it is.
struct MatchRail: View {
    let matches: [Double]
    let current: Int
    let problems: [(position: Double, warning: Bool)]
    var onSelect: (Int) -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Capsule().fill(.white.opacity(0.45))
                ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                    mark(problem.warning ? .orange : .red, at: problem.position, height: proxy.size.height)
                }
                ForEach(Array(matches.enumerated()), id: \.offset) { index, position in
                    mark(index == current ? Color.primary : Color.accentColor, at: position, height: proxy.size.height)
                        .onTapGesture { onSelect(index) }
                }
            }
        }
        .frame(width: 8)
        .padding(.vertical, 10)
        .accessibilityElement()
        .accessibilityLabel(matches.isEmpty ? "No matches" : "\(matches.count) matches in the file")
    }

    private func mark(_ color: Color, at position: Double, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(color)
            .frame(height: 3)
            .offset(y: max(0, min(height - 3, height * position)))
    }
}

// MARK: Status bar

/// What the file is and where you are in it, along the foot of the window.
struct StatusBar<Panel: View>: View {
    let document: PMDDocument
    let pageIndex: Int
    let pageCount: Int
    let zoom: Int?
    let reloadError: String?
    /// Open when the check result is clicked: the full check.
    @Binding var showsCheck: Bool
    /// A zoom picked from the percentage menu; nil fits the page.
    var onZoom: (Int?) -> Void = { _ in }
    @ViewBuilder let panel: () -> Panel

    private static var zoomSteps: [Int] { [50, 75, 100, 125, 150, 200, 300, 400] }

    var body: some View {
        HStack(spacing: 16) {
            Button { showsCheck = true } label: {
                Label(check.text, systemImage: check.symbol)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(check.color)
            }
            .buttonStyle(.plain)
            .help("Show the document check")
            .popover(isPresented: $showsCheck, arrowEdge: .top, content: panel)
            if let reloadError {
                Label("Couldn’t reload: \(reloadError)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }
            if pageCount > 0 {
                Text("Page \(pageIndex + 1) of \(pageCount)")
                if document.pageLines.indices.contains(pageIndex), let lines = document.pageLines[pageIndex] {
                    Text("Lines \(lines.lowerBound)–\(lines.upperBound)")
                }
            }
            if let size = document.info.pageSize {
                Text(PageSizeName.describe(size))
            }
            Spacer(minLength: 0)
            if let version = PMDEngine.formatVersion(document.source) { Text("PMD \(version)") }
            if let zoom {
                Menu {
                    Button("Zoom to Fit") { onZoom(nil) }
                    Divider()
                    ForEach(Self.zoomSteps, id: \.self) { step in
                        Button("\(step)%") { onZoom(step) }
                    }
                } label: {
                    Text("\(zoom)%")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.visible)
                .fixedSize()
                .help("Zoom")
            }
        }
        .font(.callout)
        .controlSize(.small)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var check: (text: String, symbol: String, color: Color) {
        let info = document.info
        if !info.valid || document.renderError != nil {
            let count = max(info.errors.count, 1)
            return (count == 1 ? "1 problem" : "\(count) problems", "xmark.octagon.fill", .red)
        }
        if !info.warnings.isEmpty {
            return (info.warnings.count == 1 ? "1 warning" : "\(info.warnings.count) warnings", "exclamationmark.triangle.fill", .orange)
        }
        return ("No problems", "checkmark.circle", .secondary)
    }
}

// MARK: Sidebar

/// What a sidebar row stands for.
enum SidebarItem: Hashable {
    case page(Int)
    case heading(Int)
}

/// The pages by name and source lines, then the document's headings. A
/// plain system sidebar: its own material, selection and arrow keys.
struct PageSidebar: View {
    @ObservedObject var controller: PDFController
    let document: PMDDocument
    var onSelectPage: (Int) -> Void = { _ in }

    @State private var selection: SidebarItem?
    @State private var showsPages = true
    @State private var showsOutline = true

    var body: some View {
        let hits = controller.pagesWithMatches
        List(selection: $selection) {
            Section(isExpanded: $showsPages) {
                ForEach(0..<controller.pageCount, id: \.self) { index in
                    pageRow(index, hasMatch: hits.contains(index))
                        .tag(SidebarItem.page(index))
                }
            } header: {
                Text("Pages")
            }
            if !controller.outline.isEmpty {
                Section(isExpanded: $showsOutline) {
                    ForEach(controller.outline) { entry in
                        Text(entry.title)
                            .lineLimit(1)
                            .padding(.leading, CGFloat(entry.depth) * 10)
                            .help(entry.title)
                            .tag(SidebarItem.heading(entry.id))
                    }
                } header: {
                    Text("Outline")
                }
            }
        }
        .listStyle(.sidebar)
        .onAppear { selection = .page(controller.pageIndex) }
        .onChange(of: controller.pageIndex) { _, index in
            // Scrolling moves the selection, unless a heading on that page is chosen.
            if case .heading(let id) = selection,
               controller.outline.first(where: { $0.id == id })?.pageIndex == index { return }
            selection = .page(index)
        }
        .onChange(of: selection) { _, item in
            switch item {
            case .page(let index):
                // The same page is the selection following the scroll, not a click.
                guard index != controller.pageIndex else { return }
                controller.go(toPage: index)
                onSelectPage(index)
            case .heading(let id):
                guard let entry = controller.outline.first(where: { $0.id == id }) else { return }
                controller.go(to: entry)
                onSelectPage(entry.pageIndex)
            case nil:
                break
            }
        }
    }

    private func pageRow(_ index: Int, hasMatch: Bool) -> some View {
        let label = document.info.labels?[safe: index]
        return HStack(spacing: 10) {
            Group {
                if let thumbnail = controller.thumbnail(of: index, size: CGSize(width: 56, height: 76)) {
                    thumbnail.resizable().aspectRatio(contentMode: .fit)
                } else {
                    Color.white
                }
            }
            .frame(width: 28, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.title(of: index, label: label))
                    .lineLimit(1)
                if let lines = document.pageLines[safe: index] ?? nil {
                    Text("Lines \(lines.lowerBound)–\(lines.upperBound)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if hasMatch {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Has matches")
            }
        }
        .padding(.vertical, 2)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
