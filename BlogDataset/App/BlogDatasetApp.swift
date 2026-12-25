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
                appDelegate.windowDidOpen(id: "main")
            }
            .onDisappear {
                appDelegate.windowDidClose(id: "main")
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
            .onAppear {
                appDelegate.windowDidOpen(id: "settings")
            }
            .onDisappear {
                appDelegate.windowDidClose(id: "settings")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var processManager: ProcessManager?
    private var activeWindowIDs: Set<String> = []

    @MainActor
    func windowDidOpen(id: String) {
        activeWindowIDs.insert(id)
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @MainActor
    func windowDidClose(id: String) {
        activeWindowIDs.remove(id)
        if activeWindowIDs.isEmpty && NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            processManager?.stopPreview()
        }
    }
}
