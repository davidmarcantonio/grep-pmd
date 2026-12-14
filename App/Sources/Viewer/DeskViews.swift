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

/// Gives each page a blue tab, hanging from its top edge, with the lines of
/// the file the page was laid out from.
@MainActor
final class LineTabOverlays: NSObject, @preconcurrency PDFPageOverlayViewProvider {
    var pageLines: [ClosedRange<Int>?] = []

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> PlatformView? {
        guard let document = view.document else { return nil }
        let index = document.index(for: page)
        guard pageLines.indices.contains(index), let lines = pageLines[index] else { return nil }
        return LineTabView(lines: lines)
    }
}

/// Draws one tab. It takes no clicks, so the page under it works as usual.
final class LineTabView: PlatformView {
    let lines: ClosedRange<Int>

    init(lines: ClosedRange<Int>) {
        self.lines = lines
        super.init(frame: .zero)
        #if os(iOS)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        contentMode = .redraw
        #endif
        setAccessibilityLabel("Lines \(lines.lowerBound) to \(lines.upperBound) of the source")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    #if os(macOS)
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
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

    private func drawTab() {
        let rows = ["L\(lines.lowerBound)", "to", "\(lines.upperBound)"]
        let font = PlatformFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: PlatformColor.white]
        let widest = rows.map { NSAttributedString(string: $0, attributes: attributes).size().width }.max() ?? 20
        let lineHeight = font.ascender - font.descender + 1
        let tab = CGRect(x: 14, y: 0, width: max(widest + 10, 26), height: lineHeight * CGFloat(rows.count) + 8)
        let accent = PlatformColor(red: 0.122, green: 0.373, blue: 0.784, alpha: 1)
        accent.setFill()
        #if os(macOS)
        let path = NSBezierPath(roundedRect: tab, xRadius: 4, yRadius: 4)
        path.fill()
        NSBezierPath(rect: CGRect(x: tab.minX, y: tab.minY, width: tab.width, height: 4)).fill()
        #else
        UIBezierPath(roundedRect: tab, byRoundingCorners: [.bottomLeft, .bottomRight], cornerRadii: CGSize(width: 4, height: 4)).fill()
        #endif
        for (index, row) in rows.enumerated() {
            let text = NSAttributedString(string: row, attributes: attributes)
            let x = tab.midX - text.size().width / 2
            text.draw(at: CGPoint(x: x, y: 4 + CGFloat(index) * lineHeight))
        }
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
    @ViewBuilder let panel: () -> Panel

    var body: some View {
        HStack(spacing: 18) {
            Button { showsCheck = true } label: {
                Text(check.text).foregroundStyle(check.color).fontWeight(.medium)
            }
            .buttonStyle(.plain)
            .help("Show the document check")
            .popover(isPresented: $showsCheck, arrowEdge: .top, content: panel)
            if let reloadError {
                Text("Couldn't reload: \(reloadError)").foregroundStyle(.red).lineLimit(1)
            }
            if pageCount > 0 {
                Text("Page \(pageIndex + 1) of \(pageCount)")
                if document.pageLines.indices.contains(pageIndex), let lines = document.pageLines[pageIndex] {
                    Text("Lines \(lines.lowerBound) to \(lines.upperBound)")
                }
            }
            if let size = document.info.pageSize {
                Text(PageSizeName.describe(size))
            }
            Spacer(minLength: 0)
            if let version = PMDEngine.formatVersion(document.source) { Text("PMD \(version)") }
            if let zoom { Text("\(zoom)%") }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 24)
        .background(Palette.sidebar)
        .overlay(alignment: .top) { Divider() }
    }

    private var check: (text: String, color: Color) {
        let info = document.info
        if !info.valid || document.renderError != nil {
            let count = max(info.errors.count, 1)
            return (count == 1 ? "1 problem" : "\(count) problems", .red)
        }
        if !info.warnings.isEmpty {
            return (info.warnings.count == 1 ? "1 warning" : "\(info.warnings.count) warnings", .orange)
        }
        return ("No problems", .accentColor)
    }
}

// MARK: Sidebar

/// The pages by name and source lines, then the document's headings.
struct PageSidebar: View {
    @ObservedObject var controller: PDFController
    let document: PMDDocument
    var onSelectPage: (Int) -> Void = { _ in }

    var body: some View {
        let hits = controller.pagesWithMatches
        List {
            Section("Pages") {
                ForEach(0..<controller.pageCount, id: \.self) { index in
                    Button {
                        controller.go(toPage: index)
                        onSelectPage(index)
                    } label: {
                        pageRow(index, hasMatch: hits.contains(index))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(index == controller.pageIndex ? Color.accentColor.opacity(0.16) : Color.clear)
                }
            }
            if !controller.outline.isEmpty {
                Section("Outline") {
                    ForEach(controller.outline) { entry in
                        Button {
                            controller.go(to: entry)
                            onSelectPage(entry.pageIndex)
                        } label: {
                            Text(entry.title)
                                .lineLimit(1)
                                .padding(.leading, CGFloat(entry.depth) * 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Palette.sidebar)
    }

    private func pageRow(_ index: Int, hasMatch: Bool) -> some View {
        let current = index == controller.pageIndex
        let label = document.info.labels?[safe: index]
        return HStack(spacing: 10) {
            Group {
                if let thumbnail = controller.thumbnail(of: index, size: CGSize(width: 44, height: 60)) {
                    thumbnail.resizable().aspectRatio(contentMode: .fit)
                } else {
                    Color.white
                }
            }
            .frame(width: 24, height: 32)
            .overlay {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(current ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: current ? 2 : 0.5)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.title(of: index, label: label))
                    .font(.callout.weight(current ? .semibold : .regular))
                    .lineLimit(1)
                if let lines = document.pageLines[safe: index] ?? nil {
                    Text("Lines \(lines.lowerBound) to \(lines.upperBound)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if hasMatch {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                    .accessibilityLabel("Has matches")
            }
        }
        .contentShape(Rectangle())
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
