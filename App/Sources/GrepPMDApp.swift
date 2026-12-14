import SwiftUI

@main
struct GrepPMDApp: App {
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        DocumentGroup(viewing: PMDDocument.self) { file in
            ViewerView(document: file.document, fileURL: file.fileURL)
                .environmentObject(settings)
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 480)
                #endif
        }
        .commands { ViewModeCommands() }

        #if os(macOS)
        Settings {
            SettingsView()
                .environmentObject(settings)
                .padding()
        }
        #endif
    }
}
