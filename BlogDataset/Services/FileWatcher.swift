import Foundation

/// Watches directories using `DispatchSource` so atomic saves (`write temp -> rename`)
/// performed by VS Code, Vim, or Git are reliably detected with zero dependencies.
final class DirectoryWatcher {
    private let queue = DispatchQueue(label: "com.dreamoyh.BlogDataset.DirectoryWatcher")
    private var sources: [DispatchSourceFileSystemObject] = []
    private var debounceWorkItem: DispatchWorkItem?
    private let debounceInterval: TimeInterval
    private let onChange: @MainActor () -> Void

    init(debounceInterval: TimeInterval = 0.3, onChange: @escaping @MainActor () -> Void) {
        self.debounceInterval = debounceInterval
        self.onChange = onChange
    }

    deinit {
        stop()
    }

    func watch(directories: [URL]) {
        stop()

        for url in directories {
            let fd = open(url.path, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .extend, .attrib],
                queue: queue
            )

            source.setEventHandler { [weak self] in
                self?.scheduleCallback()
            }

            source.setCancelHandler {
                close(fd)
            }

            source.resume()
            sources.append(source)
        }
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        for source in sources {
            source.cancel()
        }
        sources.removeAll()
    }

    private func scheduleCallback() {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                self.onChange()
            }
        }
        debounceWorkItem = item
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: item)
    }
}
