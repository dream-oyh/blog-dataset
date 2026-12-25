import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class ProcessManager {
    enum PreviewState: Equatable {
        case stopped
        case starting
        case running(url: URL)
        case failed(String)

        var isActive: Bool {
            switch self {
            case .starting, .running: return true
            default: return false
            }
        }

        var label: String {
            switch self {
            case .stopped: return "预览"
            case .starting: return "启动中…"
            case .running: return "停止预览"
            case .failed: return "预览失败"
            }
        }
    }

    enum DeployState: Equatable {
        case idle
        case running
        case succeeded
        case failed(String)
    }

    var previewState: PreviewState = .stopped
    var previewLog: String = ""

    var deployState: DeployState = .idle
    var deployLog: String = ""
    var showDeploySheet: Bool = false
    var gitStatusSummary: String = ""

    private var previewProcess: Process?
    private var previewPipe: Pipe?
    private var didAutoOpenBrowser = false

    // MARK: - Preview (`pnpm dev --port 8080`)

    func togglePreview(repoPath: String, port: Int) {
        if previewState.isActive {
            stopPreview()
        } else {
            startPreview(repoPath: repoPath, port: port)
        }
    }

    func startPreview(repoPath: String, port: Int) {
        stopPreview()
        didAutoOpenBrowser = false
        previewLog = ""
        previewState = .starting

        let targetURL = URL(string: "http://localhost:\(port)/")!
        if isPortOpen(port: port) {
            previewState = .running(url: targetURL)
            previewLog = "检测到端口 \(port) 已在运行，直接打开浏览器。\n"
            NSWorkspace.shared.open(targetURL)
            return
        }

        let process = Process()
        let pipe = Pipe()
        let escapedRepo = shellSingleQuote(repoPath)

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", "cd \(escapedRepo) && exec pnpm dev --port \(port)"]
        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appendPreviewLog(chunk)
                let cleaned = chunk.replacingOccurrences(of: #"\u{001B}\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
                if !self.didAutoOpenBrowser &&
                    (cleaned.contains("localhost:\(port)") || cleaned.contains("127.0.0.1:\(port)")) {
                    self.didAutoOpenBrowser = true
                    self.previewState = .running(url: targetURL)
                    NSWorkspace.shared.open(targetURL)
                }
            }
        }

        process.terminationHandler = { [weak self] proc in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.previewPipe?.fileHandleForReading.readabilityHandler = nil
                self.previewProcess = nil
                self.previewPipe = nil
                if case .starting = self.previewState {
                    self.previewState = .failed("进程已退出 (code \(proc.terminationStatus))")
                } else {
                    self.previewState = .stopped
                }
            }
        }

        do {
            try process.run()
            self.previewProcess = process
            self.previewPipe = pipe
        } catch {
            previewState = .failed(error.localizedDescription)
            previewLog += "启动失败：\(error.localizedDescription)\n"
        }
    }

    func openPreviewInBrowser(port: Int) {
        if let url = URL(string: "http://localhost:\(port)/") {
            NSWorkspace.shared.open(url)
        }
    }

    func stopPreview() {
        previewPipe?.fileHandleForReading.readabilityHandler = nil
        if let process = previewProcess, process.isRunning {
            let pid = process.processIdentifier
            // Terminate child vite/node processes spawned by pnpm before terminating parent.
            terminateChildren(of: pid)
            process.terminate()
        }
        previewProcess = nil
        previewPipe = nil
        previewState = .stopped
    }

    private func appendPreviewLog(_ text: String) {
        previewLog += text
        if previewLog.count > 20_000 {
            previewLog = String(previewLog.suffix(15_000))
        }
    }

    private func terminateChildren(of pid: Int32) {
        let killer = Process()
        killer.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        killer.arguments = ["-TERM", "-P", String(pid)]
        try? killer.run()
        killer.waitUntilExit()
    }

    private func isPortOpen(port: Int) -> Bool {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return false }
        defer { Darwin.close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    // MARK: - Deploy (`bash deploy_data.sh`)

    func prepareDeploy(repoPath: String) {
        deployState = .idle
        deployLog = ""
        showDeploySheet = true
        gitStatusSummary = "正在检查 git 状态…"

        Task.detached { [weak self] in
            let output = Self.runShellSync(
                "cd \(Self.shellSingleQuote(repoPath)) && git status --short"
            )
            let cleaned = Self.stripShellNoise(output)
            await MainActor.run {
                self?.gitStatusSummary = cleaned
            }
        }
    }

    func runDeploy(repoPath: String) {
        guard deployState != .running else { return }
        deployState = .running
        deployLog = "$ bash deploy_data.sh\n\n"

        let process = Process()
        let pipe = Pipe()
        let escapedRepo = shellSingleQuote(repoPath)

        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", "cd \(escapedRepo) && bash deploy_data.sh"]
        process.standardOutput = pipe
        process.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let cleaned = Self.stripShellNoise(chunk, trimOuterWhitespace: false)
            guard !cleaned.isEmpty else { return }
            Task { @MainActor [weak self] in
                self?.deployLog += cleaned
            }
        }

        process.terminationHandler = { [weak self] proc in
            Task { @MainActor [weak self] in
                pipe.fileHandleForReading.readabilityHandler = nil
                guard let self else { return }
                if proc.terminationStatus == 0 {
                    self.deployState = .succeeded
                    self.deployLog += "\n✅ 部署完成\n"
                } else {
                    self.deployState = .failed("退出码 \(proc.terminationStatus)")
                    self.deployLog += "\n❌ 部署失败（退出码 \(proc.terminationStatus)）\n"
                }
            }
        }

        do {
            try process.run()
        } catch {
            deployState = .failed(error.localizedDescription)
            deployLog += "启动失败：\(error.localizedDescription)\n"
        }
    }

    // MARK: - Helpers

    private func shellSingleQuote(_ value: String) -> String {
        Self.shellSingleQuote(value)
    }

    nonisolated private static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    nonisolated private static func stripShellNoise(_ text: String, trimOuterWhitespace: Bool = true) -> String {
        let withoutANSI = text.replacingOccurrences(
            of: #"\u{001B}\[[0-9;]*[A-Za-z]"#,
            with: "",
            options: .regularExpression
        )
        let lines = withoutANSI.components(separatedBy: "\n").filter { line in
            !line.contains("starship::print")
        }
        let joined = lines.joined(separator: "\n")
        return trimOuterWhitespace ? joined.trimmingCharacters(in: .whitespacesAndNewlines) : joined
    }

    nonisolated private static func runShellSync(_ command: String) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lic", command]
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return "执行失败：\(error.localizedDescription)"
        }
    }
}
