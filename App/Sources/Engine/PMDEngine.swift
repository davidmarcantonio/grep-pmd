import Foundation
import PmdFFI

/// One problem the reference implementation found in a file.
struct PMDProblem: Decodable, Hashable, Identifiable {
    let line: Int
    let code: String
    let message: String
    let warning: Bool

    var id: String { "\(line):\(code):\(message)" }
}

/// What the reference implementation says of a file when it opens it.
struct PMDInfo: Decodable, Hashable {
    let valid: Bool
    let problems: [PMDProblem]
    var title: String?
    var lang: String?
    var recorded: Bool?
    var pages: Int?
    var width: Double?
    var height: Double?
    var labels: [String]?
    var faces: Int?

    var errors: [PMDProblem] { problems.filter { !$0.warning } }
    var warnings: [PMDProblem] { problems.filter(\.warning) }

    /// The page size in points, if the file was laid out.
    var pageSize: CGSize? {
        guard let width, let height else { return nil }
        return CGSize(width: width, height: height)
    }
}

enum PMDEngineError: LocalizedError {
    case unreadable
    case export(String)

    var errorDescription: String? {
        switch self {
        case .unreadable: "The reader gave no answer for this file."
        case .export(let message): "The PDF could not be made: \(message)"
        }
    }
}

/// A file opened by `pmd-rs`, through the C interface in `rust/pmd-ffi`.
///
/// Not thread-safe: use one engine from one thread at a time.
final class PMDEngine {
    private let viewer: OpaquePointer

    init() {
        viewer = pmd_viewer_new()
    }

    deinit {
        pmd_viewer_free(viewer)
    }

    /// The first bytes every PMD file starts with.
    static let signature = Data("%PMD-".utf8)

    /// Whether data looks like a PMD file. `.pmd` is also Adobe PageMaker's
    /// extension, so the header decides, not the name.
    /// The pmd-rs commit the bridge was built from (see scripts/update-pmd.sh).
    static var engineRevision: String { String(cString: pmd_engine_revision()) }

    /// The format version a file declares on its first line, such as "0.1".
    static func formatVersion(_ data: Data) -> String? {
        let head = data.prefix(32)
        guard let text = String(data: head, encoding: .utf8), text.hasPrefix("%PMD-") else { return nil }
        let version = text.dropFirst(5).prefix { $0.isNumber || $0 == "." }
        return version.isEmpty ? nil : String(version)
    }

    static func looksLikePMD(_ data: Data) -> Bool {
        var body = data
        // Allow a UTF-8 byte order mark.
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        return body.starts(with: signature)
    }

    func open(_ source: Data) throws -> PMDInfo {
        let answer = source.withUnsafeBytes { raw in
            take(pmd_viewer_open(viewer, raw.bindMemory(to: UInt8.self).baseAddress, raw.count))
        }
        guard !answer.isEmpty else { throw PMDEngineError.unreadable }
        return try JSONDecoder().decode(PMDInfo.self, from: answer)
    }

    func pdf() throws -> Data {
        var error = PmdBytes(ptr: nil, len: 0)
        let pdf = take(pmd_viewer_pdf(viewer, &error))
        let message = take(error)
        guard !pdf.isEmpty else {
            throw PMDEngineError.export(String(decoding: message, as: UTF8.self))
        }
        return pdf
    }

    /// The lines of the file each page was laid out from, counted from 1,
    /// one entry per page. Nil for a page with nothing from the body. Empty
    /// when the file can't be laid out.
    static func pageLines(_ source: Data) -> [ClosedRange<Int>?] {
        let answer = source.withUnsafeBytes { raw in
            takeStatic(pmd_page_lines(raw.bindMemory(to: UInt8.self).baseAddress, raw.count))
        }
        guard let pairs = try? JSONDecoder().decode([[Int]?].self, from: answer) else { return [] }
        return pairs.map { pair in
            guard let pair, pair.count == 2, pair[0] <= pair[1] else { return nil }
            return pair[0]...pair[1]
        }
    }

    func pageSVG(_ index: Int) -> String? {
        let svg = take(pmd_viewer_page_svg(viewer, index))
        return svg.isEmpty ? nil : String(decoding: svg, as: UTF8.self)
    }

    private func take(_ bytes: PmdBytes) -> Data { Self.takeStatic(bytes) }

    private static func takeStatic(_ bytes: PmdBytes) -> Data {
        defer { pmd_bytes_free(bytes) }
        guard let ptr = bytes.ptr, bytes.len > 0 else { return Data() }
        return Data(bytes: ptr, count: bytes.len)
    }
}
