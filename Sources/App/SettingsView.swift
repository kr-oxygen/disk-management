import SwiftUI

/// Settings window (⌘,).
struct SettingsView: View {
    // AppStorage is useState that is saved to UserDefaults.
    @AppStorage(Language.storageKey) private var language = Language.english

    var body: some View {
        Form {
            Picker(tr("Language", "Язык"), selection: $language) {
                ForEach(Language.allCases) { language in
                    Text(language.name).tag(language)
                }
            }
            Text(tr(
                "The app menu and the folder dialog change after a restart.",
                "Меню программы и окно выбора папки изменятся после перезапуска."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: language) { language.applyToSystemMenus() }
    }
}
