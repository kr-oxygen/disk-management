import SwiftUI

/// Docker cleanup window.
struct DockerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: DockerModel
    /// The action waiting for confirmation.
    @State private var pending: DockerCleaner.Action?

    init(model: DockerModel = DockerModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(20)
        .frame(width: 700, height: 580)
        .task { await model.load() }
        .interactiveDismissDisabled(model.isCleaning)
        .sheet(isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if let action = pending {
                DockerConfirmation(action: action) {
                    pending = nil
                    Task { await model.perform(action) }
                } onCancel: {
                    pending = nil
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("Docker Cleanup", "Очистка Docker"))
                    .font(.title2)
                Spacer()
                if let size = model.sizeNow {
                    Text(tr("Docker file: \(size.formattedSize)", "Файл Docker: \(size.formattedSize)"))
                        .monospacedDigit()
                }
            }
            Text(tr(
                "Anything deleted here cannot be restored: it does not go to the Trash.",
                "Удалённое здесь вернуть нельзя: в Корзину оно не попадает."))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isCleaning {
            ProgressView(tr(
                "Docker is cleaning up, this may take a few minutes…",
                "Docker выполняет очистку, это может занять несколько минут…"))
        } else {
            switch model.state {
            case .loading:
                ProgressView(tr("Asking Docker…", "Спрашиваем Docker…"))
            case .failed(let message):
                ContentUnavailableView(tr(
                    "No data from Docker",
                    "Нет данных от Docker"), systemImage: "shippingbox", description: Text(message))
            case .ready(let report):
                DockerReportView(report: report, selection: $model.selectedImages) { pending = $0 }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let result = model.lastResult, !model.isCleaning {
                Text(summary(result))
                    .fixedSize(horizontal: false, vertical: true)
                if !result.errors.isEmpty {
                    ScrollView {
                        Text(result.errors.joined(separator: "\n"))
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 60)
                }
            }
            HStack {
                Button(tr("Refresh", "Обновить")) { Task { await model.load() } }
                Spacer()
                Button(tr("Close", "Закрыть")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(model.isCleaning)
        }
    }

    private func summary(_ result: DockerCleaner.Result) -> String {
        var text = tr(
            "Commands completed: \(result.completed), errors: \(result.errors.count).",
            "Выполнено команд: \(result.completed), ошибок: \(result.errors.count).")
        if let before = model.sizeBefore, let now = model.sizeNow {
            text += tr(
                " Docker file: was \(before.formattedSize), now \(now.formattedSize).",
                " Файл Docker: было \(before.formattedSize), стало \(now.formattedSize).")
                + tr(
                    " It may take a while to shrink: press Refresh in a minute.",
                    " Он может уменьшиться не сразу: нажмите «Обновить» через минуту.")
        }
        return text
    }
}

private struct DockerReportView: View {
    let report: DockerReport
    @Binding var selection: Set<DockerImage.ID>
    let onAction: (DockerCleaner.Action) -> Void

    private var selectedImages: [DockerImage] { report.images.filter { selection.contains($0.id) } }

    var body: some View {
        List {
            Section(tr("🟢 Build cache", "🟢 Кэш сборки")) {
                HStack {
                    Text(tr(
                        "Speeds up rebuilding images. The first build after cleanup will take longer.",
                        "Ускоряет повторную сборку образов. После очистки первая сборка будет дольше."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(report.buildCacheSize.formattedSize)
                        .monospacedDigit()
                    Button(tr("Clean…", "Очистить…")) { onAction(.pruneBuildCache(size: report.buildCacheSize)) }
                        .disabled(report.buildCacheSize == 0)
                }
            }
            Section(tr("Images", "Образы")) {
                HStack {
                    Text(tr(
                        "🟡 can be downloaded or built again, but images built on this computer may be impossible to restore.",
                        "🟡 можно скачать или собрать заново, но собранные на этом компьютере могут не восстановиться."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(tr("Delete Selected…", "Удалить выбранные…")) { onAction(.removeImages(selectedImages)) }
                        .disabled(selectedImages.isEmpty)
                }
                ForEach(report.images) { image in
                    imageRow(image)
                }
            }
            Section(tr(
                "🔴 Volumes: \(report.volumesSize.formattedSize)",
                "🔴 Тома: \(report.volumesSize.formattedSize)")) {
                Text(tr(
                    "These may contain databases, so the app does not delete them.",
                    "Здесь могут быть базы данных, поэтому приложение их не удаляет."))
                    .foregroundStyle(.secondary)
                ForEach(report.volumes.filter { $0.size > 0 }) { volume in
                    HStack {
                        Text(volume.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(volume.size.formattedSize)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func imageRow(_ image: DockerImage) -> some View {
        HStack {
            Toggle(tr(
                "Select \(image.name ?? "unnamed image")",
                "Выбрать \(image.name ?? "образ без имени")"), isOn: Binding(
                get: { selection.contains(image.id) },
                set: { isOn in
                    if isOn { selection.insert(image.id) } else { selection.remove(image.id) }
                }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(image.protection != nil)
            Text(image.risk.mark)
                .font(.caption2)
                .accessibilityLabel(image.risk.title)
            VStack(alignment: .leading) {
                Text(image.name ?? tr("Unnamed: \(image.imageID.prefix(19))", "Без имени: \(image.imageID.prefix(19))"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(image.protection ?? tr("Created: \(image.created)", "Создан: \(image.created)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(image.uniqueSize.formattedSize)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

/// Confirmation with the exact list of commands.
struct DockerConfirmation: View {
    let action: DockerCleaner.Action
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr(
                "Permanently delete \(action.size.formattedSize)?",
                "Удалить безвозвратно: \(action.size.formattedSize)?"))
                .font(.title2)
            Text(tr(
                "This is not the Trash: deletion cannot be undone. These commands will be run:",
                "Это не Корзина: отменить или вернуть удалённое нельзя. Будут выполнены команды:"))
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(action.commands.map(\.text).joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Spacer()
                Button(tr("Cancel", "Отмена"), role: .cancel, action: onCancel)
                    .keyboardShortcut(.defaultAction)
                Button(tr("Delete Permanently", "Удалить безвозвратно"), role: .destructive, action: onConfirm)
            }
        }
        .padding(20)
        .frame(width: 560, height: 320)
    }
}
