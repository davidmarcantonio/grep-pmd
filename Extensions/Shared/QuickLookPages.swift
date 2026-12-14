import Foundation

/// What Finder shows for a `.pmd` file: its pages as PDF, or a short text
/// saying why there are none. Shared by the preview and thumbnail extensions.
enum QuickLookPages {
    enum Result {
        case pages(pdf: Data, pageSize: CGSize)
        case problems(String)
    }

    static func make(from source: Data) -> Result {
        guard PMDEngine.looksLikePMD(source) else {
            return .problems("This isn't a Portable Markdown file. Files with the .pmd extension can also come from Adobe PageMaker.")
        }
        let engine = PMDEngine()
        do {
            let info = try engine.open(source)
            guard info.valid else {
                let lines = info.errors.prefix(12).map { problem in
                    problem.line > 0 ? "Line \(problem.line): \(problem.message)" : problem.message
                }
                return .problems((["This file can't be shown. grep-pmd found these problems:", ""] + lines).joined(separator: "\n"))
            }
            let pdf = try engine.pdf()
            return .pages(pdf: pdf, pageSize: info.pageSize ?? CGSize(width: 595, height: 842))
        } catch {
            return .problems(error.localizedDescription)
        }
    }
}
