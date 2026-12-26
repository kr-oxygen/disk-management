import SwiftUI

/// “Select for deletion” checkbox. If deletion is not allowed it is disabled, and the tooltip says why.
struct SelectToggle: View {
    // Environment is like useContext: the model is passed from above, through ResultsView.
    @Environment(CleaningModel.self) private var cleaning
    let node: ScanNode
    let path: String
    let category: Category

    var body: some View {
        let rejection = cleaning.rejection(node, path: path, category: category)
        let isInside = cleaning.isInsideSelected(path)
        Toggle(tr("Select \(node.name)", "Выбрать \(node.name)"), isOn: Binding(
            get: { isInside || cleaning.isSelected(path) },
            set: { isOn in
                if isOn {
                    cleaning.select(node, path: path, category: category)
                } else {
                    cleaning.deselect(path)
                }
            }))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(rejection != nil || isInside)
            .help(rejection?.message ?? (isInside ? tr(
                "The folder containing this is selected",
                "Выбрана папка, в которой это лежит") : tr(
                "Select for deletion",
                "Выбрать для удаления")))
    }
}

/// The same for the context menu.
struct NodeMenu: View {
    @Environment(CleaningModel.self) private var cleaning
    let node: ScanNode
    let path: String
    let category: Category

    var body: some View {
        RevealButton(path: path)
        if cleaning.isSelected(path) {
            Button(tr("Remove from Selection", "Убрать из выбранного")) { cleaning.deselect(path) }
        } else {
            Button(tr(
                "Select for Deletion",
                "Выбрать для удаления")) { cleaning.select(node, path: path, category: category) }
                .disabled(cleaning.isInsideSelected(path)
                    || cleaning.rejection(node, path: path, category: category) != nil)
        }
    }
}

/// Bottom bar showing how much is selected. Visible only when something is.
struct SelectionBar: View {
    @Environment(CleaningModel.self) private var cleaning
    let browser: FolderBrowser
    @State private var isConfirming = false

    var body: some View {
        if !cleaning.items.isEmpty || isConfirming {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    Text(tr(
                        "Selected: \(cleaning.items.count), \(cleaning.totalSize.formattedSize)",
                        "Выбрано: \(cleaning.items.count), \(cleaning.totalSize.formattedSize)"))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Button(tr("Clear Selection", "Снять выбор")) { cleaning.deselectAll() }
                        .buttonStyle(.link)
                    Spacer()
                    Button(tr("Move to Trash…", "Переместить в Корзину…"), systemImage: "trash") {
                        cleaning.results = []
                        isConfirming = true
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .sheet(isPresented: $isConfirming) {
                CleaningSheet(browser: browser)
                    .environment(cleaning)
            }
        }
    }
}

/// Confirmation and, after deletion, the outcome.
struct CleaningSheet: View {
    @Environment(CleaningModel.self) private var cleaning
    @Environment(\.dismiss) private var dismiss
    let browser: FolderBrowser
    @State private var hasAcceptedRisk = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if cleaning.results.isEmpty {
                confirmation
            } else {
                CleaningResultsView(results: cleaning.results)
                HStack {
                    Spacer()
                    Button(tr("Done", "Готово")) { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 620, height: 460)
        .interactiveDismissDisabled(cleaning.isCleaning)
    }

    @ViewBuilder
    private var confirmation: some View {
        Text(tr(
            "Move \(cleaning.totalSize.formattedSize) to Trash?",
            "Переместить в Корзину: \(cleaning.totalSize.formattedSize)?"))
            .font(.title2)
        List(cleaning.items) { item in
            HStack {
                Text(item.category.risk.mark)
                    .font(.caption)
                    .accessibilityLabel(item.category.risk.title)
                VStack(alignment: .leading) {
                    Text(item.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.path)
                    Text(item.category.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(item.size.formattedSize)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button(tr(
                    "Remove from list",
                    "Убрать из списка"), systemImage: "xmark.circle") { cleaning.deselect(item.path) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(cleaning.isCleaning)
            }
        }
        Text(tr(
            "You can put the files back from the Trash. Space is freed only when you empty it. ",
            "Файлы можно будет вернуть из Корзины. Место освободится, только когда вы её очистите. ")
            + tr(
                "It is best to quit the apps whose caches you are deleting first.",
                "Программы, чьи кэши вы удаляете, лучше сначала закрыть."))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if cleaning.hasRiskyItems {
            Toggle(tr(
                "The selection includes 🔴: personal data or unrecognised items. I have checked the list.",
                "Среди выбранного есть 🔴: личные данные или нераспознанное. Список проверен."),
                   isOn: $hasAcceptedRisk)
        }
        HStack {
            if cleaning.isCleaning { ProgressView().controlSize(.small) }
            Spacer()
            // Return triggers Cancel: deletion must not start by accident.
            Button(tr("Cancel", "Отмена"), role: .cancel) { dismiss() }
                .keyboardShortcut(.defaultAction)
                .disabled(cleaning.isCleaning)
            Button(tr("Move to Trash", "Переместить в Корзину"), role: .destructive) {
                Task { await browser.remove(cleaning.clean()) }
            }
            .disabled(cleaning.items.isEmpty || cleaning.isCleaning || cleaning.hasRiskyItems && !hasAcceptedRisk)
        }
    }
}

private struct CleaningResultsView: View {
    let results: [CleaningResult]

    var body: some View {
        let trashed = results.filter(\.isTrashed)
        let failed = results.filter { !$0.isTrashed }
        let size = trashed.reduce(0) { $0 + $1.item.size }
        Text(tr(
            "In Trash: \(size.formattedSize), items: \(trashed.count)",
            "В Корзине: \(size.formattedSize), объектов: \(trashed.count)"))
            .font(.title2)
        Text(tr(
            "To free the space, empty the Trash in Finder. Less may be freed: ",
            "Чтобы освободить место, очистите Корзину в Finder. Освободиться может меньше: ")
            + tr("some data can be shared with other files.", "часть данных бывает общей с другими файлами."))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if failed.isEmpty {
            Spacer()
        } else {
            Label(tr(
                "Not moved: \(failed.count)",
                "Не перемещено: \(failed.count)"), systemImage: "exclamationmark.triangle")
            List(failed) { result in
                VStack(alignment: .leading) {
                    Text(result.item.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(reason(result))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func reason(_ result: CleaningResult) -> String {
        switch result.outcome {
        case .trashed: ""
        case .rejected(let rejection): rejection.message
        case .failed(let message): message
        }
    }
}

/// Deletion log.
struct JournalView: View {
    @Environment(\.dismiss) private var dismiss
    let entries: [JournalEntry]

    /// “Started” records are for investigating failures; outcomes are enough for normal viewing.
    private var outcomes: [JournalEntry] { entries.filter { $0.event != .started } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Deletion Log", "Журнал удалений"))
                .font(.title2)
            if outcomes.isEmpty {
                ContentUnavailableView(tr(
                    "Nothing has been deleted yet",
                    "Пока ничего не удаляли"), systemImage: "list.bullet.rectangle")
            } else {
                List(outcomes) { entry in
                    HStack {
                        Image(systemName: icon(entry.event))
                            .frame(width: 18)
                        VStack(alignment: .leading) {
                            Text(entry.path)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(entry.path)
                            Text(details(entry))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(entry.size.formattedSize)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .contextMenu {
                        if let path = entry.trashPath { RevealButton(path: path) }
                    }
                }
            }
            HStack {
                RevealButton(path: Journal.defaultURL.path)
                    .disabled(entries.isEmpty)
                Spacer()
                Button(tr("Close", "Закрыть")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 460)
    }

    private func details(_ entry: JournalEntry) -> String {
        let date = entry.date.shortText
        return switch entry.event {
        case .started: tr("\(date) · started", "\(date) · начато")
        case .trashed: tr("\(date) · in Trash", "\(date) · в Корзине")
        case .erased: tr("\(date) · permanently deleted", "\(date) · удалено безвозвратно")
        case .failed: tr(
            "\(date) · not deleted: \(entry.error ?? "unknown error")",
            "\(date) · не удалено: \(entry.error ?? "неизвестная ошибка")")
        }
    }

    private func icon(_ event: JournalEntry.Event) -> String {
        switch event {
        case .started: "clock"
        case .trashed: "trash"
        case .erased: "shippingbox"
        case .failed: "exclamationmark.triangle"
        }
    }
}
