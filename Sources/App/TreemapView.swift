import SwiftUI

/// The current folder's contents as rectangles. Clicking a folder opens it.
struct TreemapView: View {
    /// More than this cannot be made out on screen anyway; the rest goes into one rectangle.
    private static let tileLimit = 80

    let browser: FolderBrowser
    @State private var hovered: FolderItem.ID?

    var body: some View {
        let items = browser.current.items(limit: Self.tileLimit).filter { $0.size > 0 }
        VStack(alignment: .leading, spacing: 6) {
            if browser.current.problem == .accessDenied {
                ContentUnavailableView(
                    tr("No access to this folder", "Нет доступа к этой папке"), systemImage: "lock",
                    description: Text(tr(
                        "Turn on Full Disk Access in System Settings and restart the app.",
                        "Включите «Полный доступ к диску» в настройках macOS и перезапустите приложение.")))
            } else if items.isEmpty {
                ContentUnavailableView(tr(
                    "Nothing here takes up space",
                    "Здесь ничего не занимает место"), systemImage: "folder")
            } else {
                // GeometryReader reports the size we were given, like ResizeObserver.
                GeometryReader { geometry in
                    tiles(items, size: geometry.size)
                }
                caption(items.first { $0.id == hovered })
            }
        }
        .onChange(of: browser.current.id) { hovered = nil }
    }

    private func tiles(_ items: [FolderItem], size: CGSize) -> some View {
        let rects = TreemapLayout.rects(for: items.map { Double($0.size) }, in: CGRect(origin: .zero, size: size))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(items, rects)), id: \.0.id) { item, rect in
                tile(item, rect)
            }
        }
    }

    private func tile(_ item: FolderItem, _ rect: CGRect) -> some View {
        Button {
            if let node = item.node { browser.open(node) }
        } label: {
            TileView(item: item, risk: risk(of: item), size: rect.size,
                     isHighlighted: item.id == hovered || item.id == browser.selection)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title), \(item.size.formattedSize), \(risk(of: item)?.title ?? "")")
        .onHover { isInside in
            if isInside {
                hovered = item.id
            } else if hovered == item.id {
                hovered = nil
            }
        }
        .contextMenu {
            if let node = item.node {
                NodeMenu(node: node, path: browser.path(of: node), category: browser.category(of: node))
            }
        }
        .offset(x: rect.minX, y: rect.minY)
    }

    /// The line below the map: what is under the pointer, or the legend when nothing is.
    private func caption(_ item: FolderItem?) -> some View {
        HStack(spacing: 12) {
            if let item {
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.size.formattedSize)
                    .monospacedDigit()
                Text(share(of: item))
                    .foregroundStyle(.secondary)
                if let node = item.node {
                    let category = browser.category(of: node)
                    Text("\(category.risk.mark) \(category.title)")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                legend(tr("Folder", "Папка"), ItemStyle.folder)
                legend(tr("File", "Файл"), ItemStyle.file)
                legend(tr("Other", "Остальное"), ItemStyle.rest)
            }
        }
        .font(.callout)
        .frame(height: 18)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(title)
                .foregroundStyle(.secondary)
        }
    }

    private func risk(of item: FolderItem) -> Risk? {
        item.node.map { browser.category(of: $0).risk }
    }

    private func share(of item: FolderItem) -> String {
        let share = Double(item.size) / Double(browser.current.allocatedSize)
        let format = FloatingPointFormatStyle<Double>.Percent()
            .precision(.fractionLength(0...1))
            .locale(Language.current.locale)
        return share.formatted(format)
    }
}

private struct TileView: View {
    let item: FolderItem
    let risk: Risk?
    let size: CGSize
    let isHighlighted: Bool

    var body: some View {
        let color = ItemStyle.color(item.node)
        RoundedRectangle(cornerRadius: 3)
            .fill(color.opacity(isHighlighted ? 0.55 : 0.3))
            .strokeBorder(color, lineWidth: isHighlighted ? 2 : 0.5)
            .overlay(alignment: .topLeading) {
                // A label does not fit in a small rectangle; its name is shown on hover.
                if size.width > 48, size.height > 36 {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 3) {
                            Text(item.size.formattedSize)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let risk, size.width > 68 {
                                Text(risk.mark)
                                    .font(.system(size: 7))
                            }
                        }
                    }
                    .font(.caption)
                    .padding(5)
                }
            }
            // The gap between neighbours is 2 points.
            .padding(1)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
    }
}

/// Colours and icons. Colour shows the kind of item; risk has its own mark 🟢🟡🔴.
enum ItemStyle {
    static let folder = adaptive(light: 0x257DE0, dark: 0x338CED)
    static let file = adaptive(light: 0xF47230, dark: 0xE76624)
    static let rest = Color.gray

    static func color(_ node: ScanNode?) -> Color {
        switch node?.kind {
        case .folder: folder
        case .file: file
        case nil: rest
        }
    }

    static func icon(_ node: ScanNode?) -> String {
        if node?.problem == .accessDenied { return "lock" }
        return switch node?.kind {
        case .folder: "folder.fill"
        case .file: "doc.fill"
        case nil: "ellipsis"
        }
    }

    /// Separate colours for the light and dark themes.
    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
        })
    }
}
