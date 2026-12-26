import SwiftUI

/// Main window: location and scan button at the top, scan progress or the result below.
struct ContentView: View {
    @State private var model: ScanModel
    @State private var access: AccessModel
    @State private var isChoosingFolder = false
    @State private var isShowingJournal = false
    @State private var isShowingDocker = false

    init(model: ScanModel = ScanModel(), access: AccessModel = AccessModel()) {
        _model = State(initialValue: model)
        _access = State(initialValue: access)
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(12)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 800, minHeight: 500)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            access.refresh()
        }
        .sheet(isPresented: $isShowingDocker) { DockerView() }
        .sheet(isPresented: $isShowingJournal) {
            JournalView(entries: Journal().entries())
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.target = ScanTarget(chosenFolder: url) }
        }
    }

    private var controls: some View {
        HStack {
            Menu(model.target.title) {
                Button(ScanTarget.home.title) { model.target = .home }
                Button(ScanTarget.wholeDisk.title) { model.target = .wholeDisk }
                Divider()
                Button(tr("Choose Folder…", "Выбрать папку…")) { isChoosingFolder = true }
            }
            .fixedSize()
            .disabled(model.isScanning)

            if model.isScanning {
                Button(tr("Cancel", "Отменить"), role: .cancel) { model.cancel() }
            } else {
                Button(tr("Scan", "Сканировать")) { Task { await model.scan() } }
                    .keyboardShortcut("r")
            }
            Spacer()
            AccessBadge(access: access.access)
            Button("Docker…") { isShowingDocker = true }
            Button(tr("Log", "Журнал")) { isShowingJournal = true }
            SettingsLink { Image(systemName: "gearshape") }
                .help(tr("Settings", "Настройки"))
                .accessibilityLabel(tr("Settings", "Настройки"))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            StartView(access: access.access)
        case .scanning(let progress):
            ScanProgressView(progress: progress)
        case .finished(let session):
            ResultsView(browser: session.browser, history: session.history)
                .environment(session.cleaning)
        case .failed(let message):
            ContentUnavailableView(
                tr(
                    "Could not scan",
                    "Не удалось просканировать"), systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }
}

private struct ScanProgressView: View {
    let progress: ScanProgress

    var body: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text(progress.allocatedSize.formattedSize)
                .font(.title)
                .monospacedDigit()
            Text(tr("Items: \(progress.itemCount)", "Объектов: \(progress.itemCount)"))
                .monospacedDigit()
            Text(ScanTarget.userFacingPath(progress.currentPath))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding()
    }
}
