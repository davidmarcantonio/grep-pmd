import SwiftUI

@main
struct GrepPMDApp: App {
    @StateObject private var settings = AppSettings()

    #if DEBUG && os(macOS)
    /// For checking dark mode without changing the Mac's own appearance:
    /// launch with `-GrepPMDAppearance dark`.
    init() {
        if UserDefaults.standard.string(forKey: "GrepPMDAppearance") == "dark" {
            DispatchQueue.main.async { NSApp.appearance = NSAppearance(named: .darkAqua) }
        }
    }
    #endif

    var body: some Scene {
        DocumentGroup(viewing: PMDDocument.self) { file in
            ViewerView(document: file.document, fileURL: file.fileURL)
                .environmentObject(settings)
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 480)
                .background(WindowCascade())
                #endif
        }
        .commands {
            ViewModeCommands()
            #if os(macOS)
            DocumentCommands()
            SidebarCommands()
            ToolbarCommands()
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 820)
        .windowToolbarStyle(.unified)
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environmentObject(settings)
                .padding()
        }
        #endif
    }
}
