import SwiftUI

/// Entry point. `@main` is the same as `Main()` in C#.
@main
struct DiskManagementApp: App {
    @AppStorage(Language.storageKey) private var language = Language.english
    // The models live here rather than in ContentView, so that a scan result survives a language change.
    @State private var model = ScanModel()
    @State private var access = AccessModel()

    init() {
        Language.current.applyToSystemMenus()
    }

    var body: some Scene {
        // Window rather than WindowGroup: the app has a single window.
        Window("Disk Management", id: "main") {
            ContentView(model: model, access: access)
                // A new id makes SwiftUI rebuild the view, like `key` in React: all text is read again.
                .id(language)
        }
        .defaultSize(width: 900, height: 600)

        Settings {
            SettingsView()
        }
    }
}
