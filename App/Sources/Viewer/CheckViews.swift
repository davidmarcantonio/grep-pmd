import SwiftUI

/// The toolbar badge: whether the file checks out.
struct CheckBadge: View {
    let info: PMDInfo
    let renderError: String?

    var body: some View {
        Label(title, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(tint)
    }

    private var title: String {
        // `valid` is false whenever the pages could not be laid out, which
        // includes valid files that embed no font, so name the count, not a verdict.
        if !info.valid || renderError != nil {
            let count = max(info.errors.count, 1)
            return count == 1 ? "1 problem" : "\(count) problems"
        }
        return info.warnings.isEmpty ? "Valid" : "Valid, \(info.warnings.count) warnings"
    }

    private var symbol: String {
        if !info.valid || renderError != nil { return "xmark.seal" }
        return info.warnings.isEmpty ? "checkmark.seal" : "exclamationmark.triangle"
    }

    private var tint: Color {
        if !info.valid || renderError != nil { return .red }
        return info.warnings.isEmpty ? .accentColor : .orange
    }
}

/// What the check found and what the file holds.
struct CheckPanel: View {
    let document: PMDDocument
    let fileURL: URL?
    /// Shows a line of the source, for a problem that names one.
    var onSelectLine: ((Int) -> Void)?

    var body: some View {
        let info = document.info
        Form {
            Section {
                Label(info.valid ? "File checks out" : "Pages can't be shown",
                      systemImage: info.valid ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(info.valid ? Color.accentColor : .red)
                    .font(.headline)
                if let renderError = document.renderError {
                    Text(renderError).foregroundStyle(.secondary)
                }
            }
            if !info.problems.isEmpty {
                Section(info.valid ? "Warnings" : "Problems") {
                    ForEach(info.problems) { ProblemRow(problem: $0, onSelectLine: onSelectLine) }
                }
            }
            Section("Document") {
                if let title = info.title { LabeledContent("Title", value: title) }
                LabeledContent("Format", value: PMDEngine.formatVersion(document.source).map { "PMD \($0)" } ?? "Unknown")
                if let pages = info.pages { LabeledContent("Pages", value: "\(pages)") }
                if let size = info.pageSize { LabeledContent("Page size", value: PageSizeName.describe(size)) }
                if let faces = info.faces { LabeledContent("Embedded fonts", value: "\(faces)") }
                if let lang = info.lang { LabeledContent("Language", value: lang) }
                LabeledContent("Layout recorded", value: info.recorded == true ? "Yes" : "No")
                LabeledContent("Engine", value: "pmd-rs " + PMDEngine.engineRevision.prefix(7))
                LabeledContent("File size", value: ByteCountFormatter.string(fromByteCount: Int64(document.source.count), countStyle: .file))
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 320, idealWidth: 360, minHeight: 300, idealHeight: 420)
    }
}

struct ProblemRow: View {
    let problem: PMDProblem
    var onSelectLine: ((Int) -> Void)?

    var body: some View {
        if let onSelectLine, problem.line > 0 {
            Button { onSelectLine(problem.line) } label: { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows line \(problem.line) in the source")
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: problem.warning ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(problem.warning ? .orange : .red)
                    .accessibilityHidden(true)
                Text(problem.line > 0 ? "Line \(problem.line)" : "File")
                    .font(.subheadline.weight(.semibold))
                Text(problem.code)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Text(problem.message)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}

/// Shown in place of the pages when the file can't be laid out.
struct ProblemView: View {
    let document: PMDDocument
    var onSelectLine: ((Int) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            ContentUnavailableView {
                Label("This file can't be shown", systemImage: "doc.badge.ellipsis")
            } description: {
                Text(document.renderError ?? "grep-pmd found problems that stop the pages being laid out. Fix them in the source and the pages come back as soon as the file is saved.")
            }
            .frame(maxHeight: 260)
            List(document.info.problems) { ProblemRow(problem: $0, onSelectLine: onSelectLine) }
                .frame(maxWidth: 640)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.canvas)
    }
}

enum PageSizeName {
    static func describe(_ size: CGSize) -> String {
        let named: [(String, CGSize)] = [
            ("A4", CGSize(width: 595.276, height: 841.89)),
            ("A5", CGSize(width: 419.528, height: 595.276)),
            ("Letter", CGSize(width: 612, height: 792)),
            ("Legal", CGSize(width: 612, height: 1008)),
        ]
        for (name, s) in named {
            if abs(s.width - size.width) < 1, abs(s.height - size.height) < 1 { return "\(name) portrait" }
            if abs(s.height - size.width) < 1, abs(s.width - size.height) < 1 { return "\(name) landscape" }
        }
        let mm = { (pt: Double) in Int((pt * 25.4 / 72).rounded()) }
        return "\(mm(size.width)) × \(mm(size.height)) mm"
    }
}
