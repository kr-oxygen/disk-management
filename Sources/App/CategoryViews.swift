import SwiftUI

/// What was found by category across the whole scanned location.
struct CategoryListView: View {
    @Environment(CleaningModel.self) private var cleaning
    let browser: FolderBrowser
    let onShow: () -> Void

    var body: some View {
        if browser.categoryGroups.isEmpty {
            ContentUnavailableView(
                tr("Nothing recognised", "Ничего не распознано"), systemImage: "questionmark.folder",
                description: Text(tr(
                    "There are no folders here that the app knows about.",
                    "Здесь нет папок, о которых приложение что-то знает.")))
                .frame(maxHeight: .infinity)
        } else {
            List(browser.categoryGroups) { group in
                // DisclosureGroup is a collapsible block, like <details>.
                DisclosureGroup {
                    Text(group.category.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // Selecting everything at once is only offered for 🟢: the rest must be reviewed one by one.
                    if group.category.risk == .safe, group.items.count > 1 {
                        Button(tr(
                            "Select all: \(group.items.count)",
                            "Выбрать все: \(group.items.count)")) { selectAll(group) }
                            .buttonStyle(.link)
                    }
                    ForEach(group.items) { item in
                        row(item, group.category)
                    }
                } label: {
                    HStack {
                        Text(group.category.risk.mark)
                            .font(.caption)
                            .help(group.category.risk.title)
                            .accessibilityLabel(group.category.risk.title)
                        Text(group.category.title)
                        Spacer()
                        Text(group.totalSize.formattedSize)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func row(_ item: LocatedNode, _ category: Category) -> some View {
        HStack {
            // The scanned folder itself cannot be deleted here: there would be nothing left to show.
            if item.id != browser.result.root.id {
                SelectToggle(node: item.node, path: browser.pathFromRoot(item), category: category)
            }
            Button {
                browser.showFromRoot(item)
                onShow()
            } label: {
                ItemRow(node: item.node, title: item.node.name, size: item.node.allocatedSize,
                        risk: nil, subtitle: item.folders.map(\.name).joined(separator: "/"))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func selectAll(_ group: CategoryGroup) {
        for item in group.items where item.id != browser.result.root.id {
            cleaning.select(item.node, path: browser.pathFromRoot(item), category: group.category)
        }
    }
}

/// Explains the selected item or, if nothing is selected, the current folder.
struct CategoryInfoView: View {
    let browser: FolderBrowser

    var body: some View {
        let node = browser.selectedNode
        let category = node.map { browser.category(of: $0) } ?? browser.currentCategory
        VStack(alignment: .leading, spacing: 4) {
            Text(node?.name ?? (browser.isAtRoot ? browser.rootTitle : browser.current.name))
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(category.risk.mark) \(category.risk.title): \(category.title)")
                .font(.callout)
            Text(category.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
