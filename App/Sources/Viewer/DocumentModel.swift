import Foundation
import SwiftUI

/// The document one window shows. It starts as the file the system opened,
/// and is read again whenever the file changes on disk, so a file that a
/// script, an editor or an AI tool keeps writing stays current.
@MainActor
final class DocumentModel: ObservableObject {
    @Published private(set) var document: PMDDocument
    /// Counts reloads, so views can react to one.
    @Published private(set) var generation = 0
    /// Why the last reload failed, if it did. The pages from before stay up.
    @Published private(set) var reloadError: String?

    private(set) var url: URL?
    private var watcher: DispatchSourceFileSystemObject?
    private var pending: Task<Void, Never>?

    init(document: PMDDocument, url: URL?) {
        self.document = document
        self.url = url
        self.sourceLines = SourceLine.make(document.sourceText)
    }

    /// Lines of the source, ready for the source view. Kept with the document.
    private(set) var sourceLines: [SourceLine]

    /// Starts watching the file, or moves the watch to a new location.
    func watch(_ url: URL?) {
        if url != self.url { self.url = url }
        startWatching()
    }

    func stopWatching() {
        watcher?.cancel()
        watcher = nil
        pending?.cancel()
    }

    /// Takes a newer copy that the system read, such as after a revert.
    func replace(with document: PMDDocument) {
        guard document.source != self.document.source else { return }
        install(document)
    }

    private func install(_ document: PMDDocument) {
        self.document = document
        sourceLines = SourceLine.make(document.sourceText)
        reloadError = nil
        generation += 1
    }

    private func startWatching() {
        watcher?.cancel()
        watcher = nil
        guard let url else { return }
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .delete, .rename, .attrib],
            queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            let replaced = !source.data.isDisjoint(with: [.delete, .rename])
            MainActor.assumeIsolated { self.fileChanged(replaced: replaced) }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    private func fileChanged(replaced: Bool) {
        // Editors that save atomically put a new file in place of the old
        // one, so the watch must move to the new file. Wait for writes to
        // settle before reading.
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            if replaced { self.startWatching() }
            await self.reload()
        }
    }

    /// Reads the file again and lays it out off the main thread.
    func reload() async {
        guard let url else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data != document.source else { return }
        let result = await Task.detached(priority: .userInitiated) {
            Result { try PMDDocument(source: data) }
        }.value
        switch result {
        case .success(let document): install(document)
        case .failure(let error): reloadError = error.localizedDescription
        }
    }
}
