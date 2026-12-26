import AppKit
import SwiftUI

struct MainWindowView: View {
    @Bindable var store: DatasetStore
    @Bindable var processManager: ProcessManager
    @Bindable var launchAtLogin: LaunchAtLoginManager

    @State private var showPreviewLog = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 250)
        } content: {
            ItemListView(store: store)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 360)
        } detail: {
            VStack(spacing: 0) {
                if store.externalConflicts.contains(store.selectedKind) {
                    externalConflictBanner(for: store.selectedKind)
                }
                detailEditor
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.checkForExternalChanges()
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    store.addItem(kind: store.selectedKind)
                } label: {
                    Label("新增", systemImage: "plus")
                }
                .help("新增\(store.selectedKind.singularTitle) (⌘N)")

                Button {
                    store.saveAllDirty()
                } label: {
                    Label(store.isDirty ? "保存 *" : "保存", systemImage: "square.and.arrow.down")
                }
                .disabled(!store.isDirty)
                .help("保存全部改动 (⌘S)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    processManager.togglePreview(repoPath: store.repoPath, port: store.previewPort)
                } label: {
                    Label(
                        processManager.previewState.label,
                        systemImage: processManager.previewState.isActive ? "stop.fill" : "play.fill"
                    )
                }
                .tint(processManager.previewState.isActive ? .orange : .blue)
                .help("运行 pnpm dev --port \(store.previewPort)")

                if processManager.previewState.isActive {
                    Button {
                        processManager.openPreviewInBrowser(port: store.previewPort)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .help("在浏览器打开 localhost:\(store.previewPort)")
                }

                Button {
                    processManager.prepareDeploy(repoPath: store.repoPath)
                } label: {
                    Label("部署", systemImage: "arrow.up.circle.fill")
                }
                .tint(.green)
                .help("执行 bash deploy_data.sh")
            }
        }
        .sheet(isPresented: $processManager.showDeploySheet) {
            DeploySheetView(store: store, processManager: processManager)
        }
        .sheet(isPresented: $showPreviewLog) {
            PreviewLogSheetView(processManager: processManager, port: store.previewPort)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding(
                get: { store.selectedKind },
                set: { newKind in
                    if let newKind {
                        store.selectedKind = newKind
                        store.searchText = ""
                        store.selectedItemID = nil
                        store.ensureValidSelection()
                    }
                }
            )) {
                Section("数据库") {
                    ForEach(DatasetKind.allCases) { kind in
                        HStack(spacing: 8) {
                            Label(kind.title, systemImage: kind.symbolName)
                            Spacer()
                            if store.isKindDirty(kind) {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 6, height: 6)
                            }
                            Text("\(store.count(for: kind))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .tag(kind)
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                if let error = store.errorMessage {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                } else if let status = store.statusMessage {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(previewDotColor)
                        .frame(width: 7, height: 7)
                    Text(previewStatusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !processManager.previewLog.isEmpty {
                        Button("日志") {
                            showPreviewLog = true
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                }

                HStack {
                    Button {
                        store.reloadAll()
                    } label: {
                        Label("重新加载", systemImage: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                }
            }
            .padding(10)
        }
    }

    @ViewBuilder
    private var detailEditor: some View {
        switch store.selectedKind {
        case .games:
            if let id = store.selectedItemID,
               let index = store.games.firstIndex(where: { $0.id == id }) {
                GameEditorView(
                    game: $store.games[index],
                    statuses: store.meta.gameStatuses,
                    categories: store.meta.gameCategories,
                    onChange: { store.markDirty(.games) },
                    onDelete: { store.deleteItem(kind: .games, id: id) }
                )
            } else {
                emptySelection
            }

        case .albums:
            if let id = store.selectedItemID,
               let index = store.albums.firstIndex(where: { $0.id == id }) {
                MusicEditorView(
                    record: $store.albums[index],
                    isSingle: false,
                    knownArtists: store.knownArtists,
                    knownAlbumNames: store.knownAlbumNames,
                    knownTags: store.knownMusicTags,
                    onChange: { store.markDirty(.albums) },
                    onDelete: { store.deleteItem(kind: .albums, id: id) }
                )
            } else {
                emptySelection
            }

        case .singles:
            if let id = store.selectedItemID,
               let index = store.singles.firstIndex(where: { $0.id == id }) {
                MusicEditorView(
                    record: $store.singles[index],
                    isSingle: true,
                    knownArtists: store.knownArtists,
                    knownAlbumNames: store.knownAlbumNames,
                    knownTags: store.knownMusicTags,
                    onChange: { store.markDirty(.singles) },
                    onDelete: { store.deleteItem(kind: .singles, id: id) }
                )
            } else {
                emptySelection
            }

        case .booksZh:
            if let id = store.selectedItemID,
               let index = store.booksZh.firstIndex(where: { $0.id == id }) {
                BookEditorView(
                    book: $store.booksZh[index],
                    statuses: store.meta.bookStatuses,
                    knownTags: store.knownBookTags,
                    onChange: { store.markDirty(.booksZh) },
                    onDelete: { store.deleteItem(kind: .booksZh, id: id) }
                )
            } else {
                emptySelection
            }

        case .booksEn:
            if let id = store.selectedItemID,
               let index = store.booksEn.firstIndex(where: { $0.id == id }) {
                BookEditorView(
                    book: $store.booksEn[index],
                    statuses: store.meta.bookStatuses,
                    knownTags: store.knownBookTags,
                    onChange: { store.markDirty(.booksEn) },
                    onDelete: { store.deleteItem(kind: .booksEn, id: id) }
                )
            } else {
                emptySelection
            }
        }
    }

    private var emptySelection: some View {
        ContentUnavailableView(
            "未选择条目",
            systemImage: store.selectedKind.symbolName,
            description: Text("在中间列表选择一项，或点击右上角「新增」。")
        )
    }

    private func externalConflictBanner(for kind: DatasetKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("检测到外部修改了「\(kind.title)」对应的文件，当前有未保存草稿。")
                .font(.subheadline)
            Spacer()
            Button("加载外部版本") {
                store.resolveConflictLoadExternal(kind: kind)
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
            Button("忽略") {
                store.dismissConflict(kind: kind)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.14))
    }

    private var previewDotColor: Color {
        switch processManager.previewState {
        case .stopped: return .gray
        case .starting: return .orange
        case .running: return .green
        case .failed: return .red
        }
    }

    private var previewStatusText: String {
        switch processManager.previewState {
        case .stopped: return "预览未启动"
        case .starting: return "正在启动 :\(store.previewPort)…"
        case .running: return "预览中 :\(store.previewPort)"
        case .failed: return "预览启动失败"
        }
    }
}
