import AppKit
import SwiftUI

@main
struct BlogDatasetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var store = DatasetStore()
    @State private var processManager = ProcessManager()
    @State private var launchAtLogin = LaunchAtLoginManager()

    var body: some Scene {
        MenuBarExtra("Blog Dataset", systemImage: "books.vertical.fill") {
            MenuBarPanelView(
                store: store,
                processManager: processManager,
                launchAtLogin: launchAtLogin
            )
            .onAppear {
                appDelegate.processManager = processManager
            }
        }
        .menuBarExtraStyle(.window)

        Window("Blog Dataset", id: "main") {
            MainWindowView(
                store: store,
                processManager: processManager,
                launchAtLogin: launchAtLogin
            )
            .onAppear {
                appDelegate.processManager = processManager
            }
        }
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button("保存全部改动") {
                    store.saveAllDirty()
                }
                .keyboardShortcut("s", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button("新增\(store.selectedKind.singularTitle)") {
                    store.addItem(kind: store.selectedKind)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }

        Settings {
            SettingsView(
                store: store,
                launchAtLogin: launchAtLogin
            )
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var processManager: ProcessManager?

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            processManager?.stopPreview()
        }
    }
}
