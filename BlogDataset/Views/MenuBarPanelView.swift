import AppKit
import SwiftUI

struct MenuBarPanelView: View {
    @Bindable var store: DatasetStore
    @Bindable var processManager: ProcessManager
    @Bindable var launchAtLogin: LaunchAtLoginManager

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            quickAddSection

            Divider()

            actionsSection

            Divider()

            footerSection
        }
        .padding(14)
        .frame(width: 290)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "books.vertical.fill")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Blog Dataset")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.repoExists ? Color.green : Color.red)
                        .frame(width: 6, height: 6)
                    Text(store.repoExists ? (store.isDirty ? "有未保存改动" : "已连接仓库") : "仓库路径无效")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                openMain()
            } label: {
                Text("打开窗口")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
    }

    private var quickAddSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("快速新增")
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(DatasetKind.allCases) { kind in
                    Button {
                        store.addItem(kind: kind)
                        openMain()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: kind.symbolName)
                                .frame(width: 14)
                            Text(kind.singularTitle)
                            Spacer()
                            Text("\(store.count(for: kind))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    processManager.togglePreview(repoPath: store.repoPath, port: store.previewPort)
                } label: {
                    Label(
                        processManager.previewState.label,
                        systemImage: processManager.previewState.isActive ? "stop.circle.fill" : "play.circle.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(processManager.previewState.isActive ? .orange : .blue)
                .controlSize(.small)

                Button {
                    if store.isDirty {
                        store.saveAllDirty()
                    }
                    openMain()
                    processManager.prepareDeploy(repoPath: store.repoPath)
                } label: {
                    Label("部署", systemImage: "arrow.up.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.green)
                .controlSize(.small)
            }

            if case .running = processManager.previewState {
                Button {
                    processManager.openPreviewInBrowser(port: store.previewPort)
                } label: {
                    Label("打开 localhost:\(store.previewPort)", systemImage: "safari")
                        .font(.caption)
                }
                .buttonStyle(.link)
            } else if case .failed(let msg) = processManager.previewState {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
    }

    private var footerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("开机自动启动", isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            if let msg = launchAtLogin.statusMessage {
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("设置…") {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Button("退出") {
                    processManager.stopPreview()
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func openMain() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
