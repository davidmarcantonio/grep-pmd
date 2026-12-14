import SwiftUI

/// Where settings live. Today that is this device's user defaults; an
/// iCloud key-value store can stand in later without the views changing.
protocol SettingsStore: AnyObject {
    func value(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

final class LocalSettingsStore: SettingsStore {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func value(forKey key: String) -> Any? { defaults.object(forKey: key) }
    func set(_ value: Any?, forKey key: String) { defaults.set(value, forKey: key) }
}

enum StartZoom: String, CaseIterable, Identifiable {
    case wholePage, fitWidth, actualSize
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wholePage: "Whole page"
        case .fitWidth: "Fit to width"
        case .actualSize: "Actual size"
        }
    }
}

enum PageLayout: String, CaseIterable, Identifiable {
    case continuous, single, twoUp
    var id: String { rawValue }
    var label: String {
        switch self {
        case .continuous: "Continuous scroll"
        case .single: "Single page"
        case .twoUp: "Two pages"
        }
    }
}

/// The viewer's preferences.
@MainActor
final class AppSettings: ObservableObject {
    private let store: SettingsStore

    @Published var startZoom: StartZoom { didSet { store.set(startZoom.rawValue, forKey: "startZoom") } }
    @Published var pageLayout: PageLayout { didSet { store.set(pageLayout.rawValue, forKey: "pageLayout") } }
    @Published var showsThumbnails: Bool { didSet { store.set(showsThumbnails, forKey: "showsThumbnails") } }

    init(store: SettingsStore = LocalSettingsStore()) {
        self.store = store
        startZoom = (store.value(forKey: "startZoom") as? String).flatMap(StartZoom.init) ?? .wholePage
        pageLayout = (store.value(forKey: "pageLayout") as? String).flatMap(PageLayout.init) ?? .continuous
        showsThumbnails = store.value(forKey: "showsThumbnails") as? Bool ?? true
    }
}

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Form {
            Picker("Open documents at", selection: $settings.startZoom) {
                ForEach(StartZoom.allCases) { Text($0.label).tag($0) }
            }
            Picker("Page layout", selection: $settings.pageLayout) {
                ForEach(PageLayout.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Show page thumbnails", isOn: $settings.showsThumbnails)
        }
        .formStyle(.grouped)
        .frame(minWidth: 380)
        .navigationTitle("Settings")
    }
}
