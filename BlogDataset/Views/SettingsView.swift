import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var store: DatasetStore
    @Bindable var launchAtLogin: LaunchAtLoginManager

    var body: some View {
        Form {
            Section("博客仓库") {
                HStack {
                    TextField("仓库路径", text: $store.repoPath)
                        .textFieldStyle(.roundedBorder)
                    Button("选择…") {
                        pickFolder()
                    }
                }

                HStack {
                    Circle()
                        .fill(store.repoExists ? Color.green : Color.red)
                        .frame(width: 7, height: 7)
                    Text(store.repoExists ? "已检测到 src/.vuepress/data/meta.json" : "未找到 meta.json，请检查路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重新加载") {
                        store.reloadAll()
                    }
                    .controlSize(.small)
                }
            }

            Section("预览与启动") {
                Stepper(value: $store.previewPort, in: 1024...65535) {
                    Text("本地预览端口：\(store.previewPort)")
                }

                Toggle("开机自动启动（常驻菜单栏）", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))

                if let msg = launchAtLogin.statusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 280)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = store.repoURL
        if panel.runModal() == .OK, let url = panel.url {
            store.repoPath = url.path
            store.reloadAll()
        }
    }
}
