import SwiftUI

/// Full Disk Access status. Checked again when the user comes back from System Settings.
@MainActor
@Observable
final class AccessModel {
    private(set) var access: DirectoryAccess

    init(access: DirectoryAccess = FullDiskAccess.check()) {
        self.access = access
    }

    func refresh() {
        access = FullDiskAccess.check()
    }
}

/// Start screen. If access is missing, explains right away what to do.
struct StartView: View {
    let access: DirectoryAccess

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 44))
                    .foregroundStyle(.secondary)
                Text(tr("What is taking up space?", "Что занимает место?"))
                    .font(.title)
                Text(tr(
                    "Choose where to look at the top and press Scan. Scanning does not change anything.",
                    "Выберите вверху, где искать, и нажмите «Сканировать». Сканирование ничего не меняет."))
                    .foregroundStyle(.secondary)
            }
            if access == .denied {
                AccessInstructions()
            }
        }
        .padding()
    }
}

private struct AccessInstructions: View {
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(tr("No Full Disk Access", "Нет полного доступа к диску"), systemImage: "lock")
                    .font(.headline)
                Text(tr(
                    "You can scan anyway, but some folders will stay closed and their size will not be counted. ",
                    "Сканировать можно и так, но часть папок останется закрытой, и их размер не будет учтён. ")
                    + tr("To grant access:", "Чтобы открыть доступ:"))
                Text(tr("1. Open the settings with the button below.", "1. Откройте настройки кнопкой ниже."))
                Text(tr(
                    "2. Turn on Disk Management in the list. If it is not there, add it with the “+” button.",
                    "2. Включите Disk Management в списке. Если его там нет, добавьте кнопкой «+»."))
                Text(tr("3. Restart the app.", "3. Перезапустите приложение."))
                if let url = FullDiskAccess.settingsURL {
                    Link(tr("Open Settings", "Открыть настройки"), destination: url)
                        .padding(.top, 4)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 440, alignment: .leading)
            .padding(8)
        }
    }
}

/// Short reminder in the top bar. Shows nothing when access is granted.
struct AccessBadge: View {
    let access: DirectoryAccess

    var body: some View {
        switch access {
        case .allowed:
            EmptyView()
        case .denied:
            Label(tr("No Full Disk Access", "Нет полного доступа к диску"), systemImage: "lock")
                .foregroundStyle(.secondary)
                .help(tr(
                    "Some folders are not visible. Turn on access in System Settings and restart the app.",
                    "Часть папок не видна. Включите доступ в настройках macOS и перезапустите приложение."))
        case .unknown:
            Label(tr(
                "Could not check disk access",
                "Не удалось проверить доступ к диску"), systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}
