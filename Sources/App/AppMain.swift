import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var handledURL = false

    func application(_ application: NSApplication, open urls: [URL]) {
        handledURL = true
        for url in urls {
            handleCustomURL(url)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, !self.handledURL else { return }
            self.showManualStatusAlert()
        }
    }

    private func handleCustomURL(_ url: URL) {
        guard url.scheme == "xpy-minimal-right-click" else {
            NSApp.terminate(nil)
            return
        }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            NSApp.terminate(nil)
            return
        }
        let items = components.queryItems ?? []

        switch url.host {
        case "terminal", "iterm":
            if let path = items.first(where: { $0.name == "path" })?.value, !path.isEmpty {
                let targetDir = CoreLogic.resolveDirectory(forPath: path)
                openInTerminal(directory: targetDir)
            } else {
                NSApp.terminate(nil)
            }
        case "new-file":
            let fileType = items.first(where: { $0.name == "type" })?.value ?? "json"
            let dirPath = items.first(where: { $0.name == "dir" })?.value ?? ""
            let silent = items.first(where: { $0.name == "silent" })?.value == "1"
            guard !dirPath.isEmpty else {
                NSApp.terminate(nil)
                return
            }
            createNewFile(type: fileType, inPath: dirPath, silent: silent)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.terminate(nil)
            }
        case "crossover":
            let path = items.first(where: { $0.name == "path" })?.value ?? ""
            let bottle = items.first(where: { $0.name == "bottle" })?.value
            guard !path.isEmpty else {
                NSApp.terminate(nil)
                return
            }
            launchInCrossOver(filePath: path, preferredBottle: bottle)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NSApp.terminate(nil)
            }
        default:
            NSApp.terminate(nil)
        }
    }

    // MARK: - CrossOver

    private func launchInCrossOver(filePath: String, preferredBottle: String?) {
        let fm = FileManager.default
        let wineBin = "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine"
        guard fm.isExecutableFile(atPath: wineBin) else {
            showAlertMain(title: "未找到 CrossOver", message: "未找到可执行文件：\n\(wineBin)", style: .warning)
            return
        }
        guard fm.fileExists(atPath: filePath) else {
            showAlertMain(title: "目标文件不存在", message: "未找到：\n\(filePath)", style: .warning)
            return
        }

        let configuredDir = UserDefaults(suiteName: "com.codeweavers.CrossOver")?.string(forKey: "BottleDir")
        guard let resolved = CoreLogic.resolveCrossOverBottle(
            preferredBottle: preferredBottle,
            configuredBottleDir: configuredDir
        ) else {
            let searched = CoreLogic.candidateCrossOverBottleDirs(configuredBottleDir: configuredDir)
                .joined(separator: "\n")
            showAlertMain(
                title: "未找到 CrossOver 容器",
                message: "未在以下目录中找到有效容器（需包含 cxbottle.conf）：\n\(searched)\n\n请先在 CrossOver 中创建容器后再重试。",
                style: .warning
            )
            return
        }

        let fileURL = URL(fileURLWithPath: filePath)
        let workDir = fileURL.deletingLastPathComponent().path
        let ext = fileURL.pathExtension.lowercased()
        let modeFlag = (ext == "exe") ? "--cx-app" : "--start"

        let logDir = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Logs")
        try? fm.createDirectory(atPath: logDir, withIntermediateDirectories: true)
        let logFile = (logDir as NSString).appendingPathComponent("minimal-right-click-crossover.log")

        let header = "\n=== [\(ISO8601DateFormatter().string(from: Date()))] launch bottle=\(resolved.bottleName) bottleDir=\(resolved.bottleDir) mode=\(modeFlag) workdir=\(workDir) file=\(filePath) ===\n"
        if let data = header.data(using: .utf8) {
            if fm.fileExists(atPath: logFile), let fh = FileHandle(forWritingAtPath: logFile) {
                fh.seekToEndOfFile()
                fh.write(data)
                fh.closeFile()
            } else {
                try? data.write(to: URL(fileURLWithPath: logFile))
            }
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            "-c",
            "nohup \"$1\" --bottle \"$2\" --workdir \"$3\" \"$4\" \"$5\" </dev/null >>\"$6\" 2>&1 &",
            "_",
            wineBin,
            resolved.bottleName,
            workDir,
            modeFlag,
            filePath,
            logFile
        ]
        var env = ProcessInfo.processInfo.environment
        env["CX_BOTTLE_PATH"] = resolved.bottleDir
        proc.environment = env

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            showAlertMain(title: "CrossOver 启动失败", message: error.localizedDescription, style: .warning)
        }
    }

    // MARK: - New File

    private func createNewFile(type: String, inPath rawPath: String, silent: Bool) {
        guard let tpl = CoreLogic.templates[type.lowercased()] else {
            if !silent {
                showAlertMain(title: "新建文件失败", message: "不支持的文件类型：\(type)", style: .warning)
            }
            return
        }

        let targetDir = CoreLogic.resolveDirectory(forPath: rawPath)
        let fm = FileManager.default
        let dstURL = CoreLogic.uniqueDestinationURL(
            in: targetDir,
            originalName: "\(tpl.baseName).\(tpl.ext)",
            isDirectory: false
        )

        do {
            guard let data = tpl.content.data(using: .utf8) else {
                throw NSError(domain: "MinimalRightClick", code: 1, userInfo: [NSLocalizedDescriptionKey: "模板编码失败"])
            }
            try data.write(to: dstURL, options: .atomic)
            if !silent {
                NSWorkspace.shared.activateFileViewerSelecting([dstURL])
            }
        } catch {
            guard !silent else { return }
            if !fm.isWritableFile(atPath: targetDir.path) {
                showAlertMain(title: "无法在此处新建文件", message: "当前目录没有写入权限：\n\(targetDir.path)", style: .warning)
            } else {
                showAlertMain(title: "新建文件失败", message: "无法创建 \(dstURL.lastPathComponent)：\n\(error.localizedDescription)", style: .warning)
            }
        }
    }

    // MARK: - Terminal (iTerm2 -> Terminal.app Fallback)

    private func openInTerminal(directory: URL) {
        guard let resolved = CoreLogic.resolveTerminalApp(
            appURLForBundleID: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        ) else {
            showAlertMain(title: "未找到可用终端", message: "未检测到 iTerm2 或 macOS 系统自带「终端」。", style: .warning)
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([directory], withApplicationAt: resolved.appURL, configuration: config) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - UI

    private func showAlertMain(title: String, message: String, style: NSAlert.Style) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: "好的")
        alert.runModal()
    }

    private func showManualStatusAlert() {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.6.0"
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "极简右键 v\(version)"
        alert.informativeText = """
        已在访达右键菜单中配置：
        • 新建 → JSON 文件
        • 进入终端（优先 iTerm2，未安装自动回退系统终端）
        • 拷贝路径
        • 在 CrossOver 运行（仅已安装 CrossOver 且选中 .exe/.bat/.cmd/.msi/.lnk 时显示）
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好的")
        alert.addButton(withTitle: "打开扩展设置")
        if alert.runModal() == .alertSecondButtonReturn,
           let prefURL = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
            NSWorkspace.shared.open(prefURL)
        }
        NSApp.terminate(nil)
    }
}

@main
struct MinimalRightClickApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
