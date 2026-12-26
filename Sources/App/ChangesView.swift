import SwiftUI

/// The Changes tab: what has grown and shrunk since an earlier scan.
struct ChangesView: View {
    let history: HistoryModel
    let browser: FolderBrowser
    let onShow: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let error = history.saveError {
                Label(tr(
                    "This result was not saved for comparison: \(error)",
                    "Этот результат не сохранён для сравнения: \(error)"), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .padding(8)
            }
            if !history.earlier.isEmpty {
                Picker(tr("Compare with", "Сравнить с"), selection: Binding(
                    get: { history.selected?.id },
                    set: { id in
                        if let saved = history.earlier.first(where: { $0.id == id }) {
                            Task { await history.compare(with: saved) }
                        }
                    })) {
                    ForEach(history.earlier) { saved in
                        Text(saved.date.shortText).tag(Optional(saved.id))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch history.state {
        case .noEarlier:
            ContentUnavailableView(
                tr("Nothing to compare with yet", "Пока не с чем сравнить"), systemImage: "clock.arrow.circlepath",
                description: Text(tr(
                    "Scan this location again later, and what has changed will appear here.",
                    "Просканируйте это место ещё раз позже, и здесь появится, что изменилось.")))
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView(tr(
                "No comparison",
                "Нет сравнения"), systemImage: "exclamationmark.triangle", description: Text(message))
        case .ready(let old, let changes):
            List {
                Section {
                    HStack {
                        Text(tr("Total", "Всего"))
                            .fontWeight(.semibold)
                        Spacer()
                        Text((history.current.totalSize - old.totalSize).formattedChange)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }
                    if old.hasFullAccess != history.current.hasFullAccess {
                        Label(tr(
                            "One of the scans had no Full Disk Access, so some of the changes are not real.",
                            "В одном из сканирований не было полного доступа к диску, поэтому часть изменений мнимая."),
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                    }
                    if changes.isEmpty {
                        Text(tr(
                            "No notable changes: only 50 MB and more is shown.",
                            "Заметных изменений нет: показываем от 50 МБ."))
                            .foregroundStyle(.secondary)
                    }
                }
                section(tr("Grown", "Выросло"), changes.filter { $0.delta > 0 })
                section(tr("Shrunk", "Уменьшилось"), changes.filter { $0.delta < 0 })
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ changes: [SizeChange]) -> some View {
        if !changes.isEmpty {
            Section(title) {
                ForEach(changes) { change in
                    let located = browser.result.root.locate(change.path)
                    Button {
                        if let located {
                            browser.showFromRoot(located)
                            onShow()
                        }
                    } label: {
                        ChangeRow(change: change, rootTitle: browser.rootTitle)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(located == nil)
                    .help(change.path.isEmpty ? browser.rootTitle : change.path)
                }
            }
        }
    }
}

private struct ChangeRow: View {
    let change: SizeChange
    let rootTitle: String

    var body: some View {
        let parts = change.path.split(separator: "/")
        HStack {
            Image(systemName: change.delta > 0 ? "arrow.up" : "arrow.down")
                .foregroundStyle(.secondary)
                .frame(width: 14)
                .accessibilityLabel(change.delta > 0 ? tr("Grown", "Выросло") : tr("Shrunk", "Уменьшилось"))
            VStack(alignment: .leading) {
                Text(parts.last.map(String.init) ?? rootTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(details(folder: parts.dropLast().joined(separator: "/")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(change.delta.formattedChange)
                .monospacedDigit()
            Text(change.category.risk.mark)
                .font(.caption2)
                .help("\(change.category.risk.title): \(change.category.title)")
                .accessibilityLabel(change.category.risk.title)
        }
    }

    private func details(folder: String) -> String {
        var notes: [String] = []
        if change.oldSize == nil { notes.append(tr("new", "новое")) }
        if change.newSize == nil { notes.append(tr("gone", "исчезло")) }
        if change.isRemainder { notes.append(tr("everything else inside", "остальное внутри")) }
        if !folder.isEmpty { notes.append(folder) }
        return notes.isEmpty ? change.category.title : notes.joined(separator: " · ")
    }
}

extension Int64 {
    /// “+1.2 GB”, “−300 MB”.
    var formattedChange: String {
        (self > 0 ? "+" : self < 0 ? "−" : "") + Swift.abs(self).formattedSize
    }
}

extension Date {
    /// DD/MM/YYYY HH:MM
    var shortText: String {
        formatted(Date.VerbatimFormatStyle(
            format: """
            \(day: .twoDigits)/\(month: .twoDigits)/\(year: .defaultDigits) \
            \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)
            """,
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }
}
