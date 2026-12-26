import SwiftUI

/// The result: path, treemap with a list, and a summary.
struct ResultsView: View {
    let browser: FolderBrowser
    let history: HistoryModel

    var body: some View {
        VStack(spacing: 0) {
            BreadcrumbsView(browser: browser)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Divider()
            HSplitView {
                TreemapView(browser: browser)
                    .padding(8)
                    .frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)
                ItemListView(browser: browser, history: history)
                    .frame(minWidth: 320, idealWidth: 360, maxWidth: 500, maxHeight: .infinity)
            }
            SelectionBar(browser: browser)
            Divider()
            SummaryBar(browser: browser)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
    }
}

private struct BreadcrumbsView: View {
    let browser: FolderBrowser

    var body: some View {
        HStack {
            Button(tr("Up", "Вверх"), systemImage: "chevron.up") { browser.goUp() }
                .labelStyle(.iconOnly)
                .keyboardShortcut(.upArrow)
                .disabled(browser.isAtRoot)
                .help(tr("One level up (⌘↑)", "На уровень выше (⌘↑)"))
            // A short path sits on the left; a long one scrolls and shows its end.
            ViewThatFits(in: .horizontal) {
                crumbs
                ScrollView(.horizontal, showsIndicators: false) { crumbs }
                    .defaultScrollAnchor(.trailing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(browser.current.allocatedSize.formattedSize)
                .monospacedDigit()
                .fontWeight(.semibold)
        }
    }

    private var crumbs: some View {
        HStack(spacing: 4) {
            // The level number works as an id: crumbs are only added and removed at the end.
            ForEach(Array(browser.folders.enumerated()), id: \.offset) { level, folder in
                if level > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button(level == 0 ? browser.rootTitle : folder.name) { browser.goBack(toLevel: level) }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .fontWeight(level == browser.folders.count - 1 ? .semibold : .regular)
            }
        }
    }
}

private struct ItemListView: View {
    private enum Mode {
        case categories
        case changes
        case folder
        case largestFiles
    }

    @Bindable var browser: FolderBrowser
    let history: HistoryModel
    @State private var mode = Mode.categories

    var body: some View {
        VStack(spacing: 0) {
            Picker(tr("List", "Список"), selection: $mode) {
                Text(tr("Categories", "Категории")).tag(Mode.categories)
                Text(tr("Changes", "Изменения")).tag(Mode.changes)
                Text(tr("Folder", "Папка")).tag(Mode.folder)
                Text(tr("Files", "Файлы")).tag(Mode.largestFiles)
                    .help(tr("The largest files at any depth", "Самые большие файлы на любой глубине"))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)
            switch mode {
            case .categories: CategoryListView(browser: browser) { mode = .folder }
            case .changes: ChangesView(history: history, browser: browser) { mode = .folder }
            case .folder: folderList
            case .largestFiles: largestFilesList
            }
            if mode == .folder || mode == .largestFiles {
                Divider()
                CategoryInfoView(browser: browser)
                    .padding(12)
            }
        }
        // A file on the map is only selected, so show it in the folder list right away.
        .onChange(of: browser.selection) { _, selection in
            if selection != nil { mode = .folder }
        }
        .onChange(of: browser.current.id) {
            if mode == .categories || mode == .changes { mode = .folder }
        }
    }

    private var folderList: some View {
        List(browser.items, selection: $browser.selection) { item in
            HStack {
                if let node = item.node {
                    SelectToggle(node: node, path: browser.path(of: node), category: browser.category(of: node))
                }
                ItemRow(node: item.node, title: item.title, size: item.size,
                        risk: item.node.map { browser.category(of: $0).risk })
            }
        }
        // primaryAction is a double click or Return.
        .contextMenu(forSelectionType: FolderItem.ID.self) { ids in
            if let node = node(ids) {
                NodeMenu(node: node, path: browser.path(of: node), category: browser.category(of: node))
            }
        } primaryAction: { ids in
            if let node = node(ids) { browser.open(node) }
        }
    }

    private var largestFilesList: some View {
        List(browser.largestFiles) { file in
            let path = browser.path(of: file.node, subfolders: file.folders)
            let category = browser.category(of: file.node)
            HStack {
                SelectToggle(node: file.node, path: path, category: category)
                Button {
                    browser.showInFolder(file)
                    mode = .folder
                } label: {
                    ItemRow(node: file.node, title: file.node.name, size: file.node.allocatedSize,
                            risk: category.risk, subtitle: file.folders.map(\.name).joined(separator: "/"))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(path)
            }
            .contextMenu { NodeMenu(node: file.node, path: path, category: category) }
        }
    }

    private func node(_ ids: Set<FolderItem.ID>) -> ScanNode? {
        browser.items.first { ids.contains($0.id) }?.node
    }
}

struct ItemRow: View {
    let node: ScanNode?
    let title: String
    let size: Int64
    let risk: Risk?
    var subtitle = ""

    var body: some View {
        HStack {
            Image(systemName: ItemStyle.icon(node))
                .foregroundStyle(ItemStyle.color(node))
                .frame(width: 18)
            VStack(alignment: .leading) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let note = problemText ?? (subtitle.isEmpty ? nil : subtitle) {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Text(node?.problem == nil || size > 0 ? size.formattedSize : "—")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(risk?.mark ?? "")
                .font(.caption2)
                .frame(width: 14)
                .help(risk?.title ?? "")
                .accessibilityLabel(risk?.title ?? "")
        }
    }

    private var problemText: String? {
        switch node?.problem {
        case .accessDenied: tr("No access", "Нет доступа")
        case .otherVolume: tr("Another volume, not counted", "Другой том, не считаем")
        case .notDownloaded: tr("Only in iCloud", "Только в iCloud")
        case .failed(let code): tr("Read error (\(code))", "Ошибка чтения (\(code))")
        case nil: nil
        }
    }
}

struct RevealButton: View {
    let path: String

    var body: some View {
        Button(tr("Show in Finder", "Показать в Finder")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
        }
    }
}

private struct SummaryBar: View {
    let browser: FolderBrowser
    @State private var isShowingDenied = false

    var body: some View {
        HStack(spacing: 16) {
            Text(tr("Items: \(browser.result.root.itemCount)", "Объектов: \(browser.result.root.itemCount)"))
            Text(tr(
                "Time: \(browser.result.duration.components.seconds) s",
                "Время: \(browser.result.duration.components.seconds) с"))
            if let unaccounted = browser.result.unaccountedSize {
                Text(tr("Not accounted for: \(unaccounted.formattedSize)", "Не учтено: \(unaccounted.formattedSize)"))
                    .help(tr("Closed folders and internal disk data", "Закрытые папки и служебные данные диска"))
            }
            if browser.result.failedCount > 0 {
                Label(tr(
                    "Not read: \(browser.result.failedCount)",
                    "Не прочитано: \(browser.result.failedCount)"), systemImage: "exclamationmark.triangle")
            }
            Spacer()
            if !browser.deniedPaths.isEmpty {
                Button(tr(
                    "Folders without access: \(browser.deniedPaths.count)",
                    "Нет доступа к папкам: \(browser.deniedPaths.count)"), systemImage: "lock") {
                    isShowingDenied = true
                }
                .buttonStyle(.link)
                .popover(isPresented: $isShowingDenied) {
                    ScrollView {
                        Text(browser.deniedPaths.joined(separator: "\n"))
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .frame(width: 560, height: 300)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
