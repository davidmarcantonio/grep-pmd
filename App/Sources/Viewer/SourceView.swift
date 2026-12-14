import SwiftUI

/// One row of the source view: a line of the file, or a fold standing for
/// the encoded data of an embedded font or image.
struct SourceLine: Identifiable, Hashable {
    enum Kind: Hashable {
        /// A `%PMD` section marker.
        case marker
        /// A `key: value` line of the meta section.
        case meta
        /// A line of the body.
        case body
        /// Style, layout, form and other sections.
        case other
        /// The encoded data of an asset, folded into one row.
        case fold(lines: Int, what: String)
    }

    /// The line number in the file, counted from 1. A fold has the number of
    /// its first line.
    let number: Int
    let text: String
    let kind: Kind

    var id: Int { number }

    /// Longer lines are cut on screen. PMD wraps asset data, so only a
    /// hand-made file would have one this long.
    static let longest = 2_000

    static func make(_ source: String) -> [SourceLine] {
        var rows: [SourceLine] = []
        var section = ""
        var fold: (start: Int, count: Int, what: String)?

        func closeFold() {
            if let open = fold {
                rows.append(SourceLine(number: open.start, text: "", kind: .fold(lines: open.count, what: open.what)))
                fold = nil
            }
        }

        var number = 0
        source.enumerateLines { line, _ in
            number += 1
            if line.hasPrefix("%PMD") {
                closeFold()
                section = line
                rows.append(SourceLine(number: number, text: line, kind: .marker))
                return
            }
            if section.hasPrefix("%PMD:asset") {
                if fold == nil {
                    let what = section.contains(" image/") ? "image data" : section.contains(" font/") ? "font data" : "encoded data"
                    fold = (number, 0, what)
                }
                fold?.count += 1
                return
            }
            let text = line.count > longest ? String(line.prefix(longest)) + "…" : line
            let kind: Kind = section == "%PMD:meta" ? .meta : section == "%PMD:body" ? .body : .other
            rows.append(SourceLine(number: number, text: text, kind: kind))
        }
        closeFold()
        return rows
    }
}

/// The file as text, with line numbers. The lines of the page in view are
/// marked, search hits are highlighted, and a click on a line shows its page.
struct SourceView: View {
    let lines: [SourceLine]
    /// The lines of the page in view.
    let pageLines: ClosedRange<Int>?
    /// Lines with a problem, and whether each is only a warning.
    let problems: [Int: Bool]
    let query: String
    /// Whether the view opens at the lines of the page in view (Split), or
    /// at the top of the file (Source).
    var followsPage = false
    /// A line to scroll to. Cleared once it is shown.
    @Binding var focus: Int?
    var onSelect: (Int) -> Void = { _ in }

    @ScaledMetric(relativeTo: .body) private var fontSize: CGFloat = 12

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        row(line)
                            .id(line.number)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .leading) {
                    // A gutter for the line numbers, as in a Mac code editor.
                    HStack(spacing: 0) {
                        Palette.gutter.frame(width: 46)
                        Divider()
                    }
                }
            }
            .onChange(of: focus) { _, line in
                guard let line else { return }
                let target = lines.last(where: { $0.number <= line })?.number ?? line
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(target, anchor: .top) }
                focus = nil
            }
            .onAppear {
                if followsPage, let first = pageLines?.lowerBound { proxy.scrollTo(first, anchor: .top) }
            }
        }
        .font(.system(size: fontSize, design: .monospaced))
        .background(Palette.source)
        .accessibilityLabel("Source")
    }

    private func row(_ line: SourceLine) -> some View {
        let inPage = pageLines?.contains(line.number) ?? false
        let problem = problems[line.number]
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(line.number)")
                .monospacedDigit()
                .foregroundStyle(inPage ? Color.accentColor : Palette.lineNumber)
                .frame(minWidth: 40, alignment: .trailing)
            // Long lines wrap; the wrapped part stays in the text column.
            content(line)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
        .padding(.trailing, 12)
        .background(alignment: .leading) {
            ZStack(alignment: .leading) {
                if let problem {
                    (problem ? Color.orange : Color.red).opacity(0.14)
                } else if !query.isEmpty, line.text.localizedCaseInsensitiveContains(query) {
                    Palette.match.opacity(0.35)
                }
                if inPage || problem != nil {
                    Rectangle()
                        .fill(problem.map { $0 ? Color.orange : Color.red } ?? Color.accentColor)
                        .frame(width: 3)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelect(line.number) }
        .accessibilityElement(children: .combine)
        .accessibilityHint(inPage ? "On the page in view" : "Shows the page this line is on")
    }

    @ViewBuilder
    private func content(_ line: SourceLine) -> some View {
        switch line.kind {
        case .fold(let count, let what):
            Text("⋯ \(count.formatted()) lines of \(what)")
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .background(Palette.fold, in: RoundedRectangle(cornerRadius: 4))
        case .marker:
            Text(verbatim: line.text).fontWeight(.semibold).foregroundStyle(Color.accentColor)
        case .meta:
            highlighted(line.text).foregroundStyle(Palette.metaText)
        case .body:
            highlighted(line.text).foregroundStyle(.primary)
        case .other:
            highlighted(line.text).foregroundStyle(.secondary)
        }
    }

    private func highlighted(_ text: String) -> Text {
        guard !query.isEmpty else { return Text(verbatim: text) }
        var attributed = AttributedString(text)
        var searchStart = text.startIndex
        while let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<text.endIndex) {
            if let lower = AttributedString.Index(range.lowerBound, within: attributed),
               let upper = AttributedString.Index(range.upperBound, within: attributed) {
                attributed[lower..<upper].backgroundColor = Palette.match
                attributed[lower..<upper].underlineStyle = .single
            }
            searchStart = range.upperBound
        }
        return Text(attributed)
    }
}
