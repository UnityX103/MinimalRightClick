import Cocoa
import Darwin
import FinderSync

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    private var volumeObserverTokens: [NSObjectProtocol] = []
    private static let windowsExtensions: Set<String> = ["exe", "bat", "cmd", "msi", "lnk"]
    private static let crossOverAppPath = "/Applications/CrossOver.app"

    override init() {
        super.init()
        updateMonitoredDirectories()
        let nc = NSWorkspace.shared.notificationCenter
        let mountToken = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateMonitoredDirectories()
        }
        let unmountToken = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateMonitoredDirectories()
        }
        volumeObserverTokens = [mountToken, unmountToken]
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        for token in volumeObserverTokens { nc.removeObserver(token) }
    }

    private func updateMonitoredDirectories() {
        var dirs: Set<URL> = [
            URL(fileURLWithPath: "/")
        ]
        if let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) {
            for vol in volumes { dirs.insert(vol) }
        }
        FIFinderSyncController.default().directoryURLs = dirs
    }

    private func whiteSymbolImage(named name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else {
            return nil
        }

        let ptSize = NSSize(width: 16, height: 16)
        let pxW = 32
        let pxH = 32
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = ptSize

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            let rect = NSRect(origin: .zero, size: ptSize)
            let symSize = base.size
            let scale = min((ptSize.width - 1.5) / max(symSize.width, 1), (ptSize.height - 1.5) / max(symSize.height, 1))
            let drawW = symSize.width * scale
            let drawH = symSize.height * scale
            let drawRect = NSRect(
                x: (ptSize.width - drawW) / 2.0,
                y: (ptSize.height - drawH) / 2.0,
                width: drawW,
                height: drawH
            )
            base.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSColor.white.setFill()
            rect.fill(using: .sourceAtop)
        }
        NSGraphicsContext.restoreGraphicsState()

        let img = NSImage(size: ptSize)
        img.addRepresentation(rep)
        img.isTemplate = false
        return img
    }

    private func isCrossOverInstalled() -> Bool {
        FileManager.default.fileExists(atPath: Self.crossOverAppPath)
    }

    private func realUserHomeDirectory() -> String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }

    private func hasSteamBottleHint() -> Bool {
        let fm = FileManager.default
        let home = realUserHomeDirectory() as NSString
        let candidates = [
            home.appendingPathComponent("Library/Application Support/CrossOver/Bottles/Steam/cxbottle.conf"),
            home.appendingPathComponent("Documents/Steam/cxbottle.conf")
        ]
        return candidates.contains { fm.fileExists(atPath: $0) }
    }

    private func firstSelectedWindowsExecutable() -> URL? {
        let selected = FIFinderSyncController.default().selectedItemURLs() ?? []
        for url in selected {
            if Self.windowsExtensions.contains(url.pathExtension.lowercased()) {
                return url
            }
        }
        return nil
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }
        let menu = NSMenu(title: "")

        // 0. 在 CrossOver 运行（仅已安装 CrossOver 且选中 Windows 可执行文件时显示在最上方）
        if menuKind == .contextualMenuForItems,
           isCrossOverInstalled(),
           let winURL = firstSelectedWindowsExecutable() {
            let title = hasSteamBottleHint() ? "在 CrossOver (Steam) 运行" : "在 CrossOver 运行"
            let cxItem = NSMenuItem(title: title, action: #selector(runInCrossOver(_:)), keyEquivalent: "")
            cxItem.target = self
            cxItem.representedObject = winURL.path
            cxItem.image = whiteSymbolImage(named: "play.circle")
            menu.addItem(cxItem)
        }

        // 1. 新建 (submenu)
        let newParent = NSMenuItem(title: "新建", action: nil, keyEquivalent: "")
        newParent.image = whiteSymbolImage(named: "doc.badge.plus")
        let newSubmenu = NSMenu(title: "新建")
        let jsonItem = NSMenuItem(title: "JSON 文件", action: #selector(createNewFile(_:)), keyEquivalent: "")
        jsonItem.target = self
        jsonItem.representedObject = "json"
        jsonItem.image = whiteSymbolImage(named: "curlybraces")
        newSubmenu.addItem(jsonItem)
        newParent.submenu = newSubmenu
        menu.addItem(newParent)

        // 2. 进入终端
        let terminalItem = NSMenuItem(title: "进入终端", action: #selector(openInTerminal(_:)), keyEquivalent: "")
        terminalItem.target = self
        terminalItem.image = whiteSymbolImage(named: "chevron.right.square")
        menu.addItem(terminalItem)

        // 3. 拷贝路径
        let copyItem = NSMenuItem(title: "拷贝路径", action: #selector(copyPath(_:)), keyEquivalent: "")
        copyItem.target = self
        copyItem.image = whiteSymbolImage(named: "link")
        menu.addItem(copyItem)

        return menu
    }

    @objc private func runInCrossOver(_ sender: AnyObject?) {
        let path: String?
        if let rep = (sender as? NSMenuItem)?.representedObject as? String, !rep.isEmpty {
            path = rep
        } else {
            path = firstSelectedWindowsExecutable()?.path
        }
        guard let targetPath = path else { return }

        var comps = URLComponents()
        comps.scheme = "xpy-minimal-right-click"
        comps.host = "crossover"
        comps.queryItems = [
            URLQueryItem(name: "path", value: targetPath)
        ]
        guard let launchURL = comps.url else { return }
        NSWorkspace.shared.open(launchURL)
    }

    @objc private func createNewFile(_ sender: AnyObject?) {
        let fileType = (sender as? NSMenuItem)?.representedObject as? String ?? "json"
        let controller = FIFinderSyncController.default()
        let targetDir: URL?
        if let container = controller.targetedURL() {
            targetDir = container
        } else if let first = controller.selectedItemURLs()?.first {
            targetDir = first.deletingLastPathComponent()
        } else {
            targetDir = nil
        }
        guard let dir = targetDir else { return }

        var comps = URLComponents()
        comps.scheme = "xpy-minimal-right-click"
        comps.host = "new-file"
        comps.queryItems = [
            URLQueryItem(name: "type", value: fileType),
            URLQueryItem(name: "dir", value: dir.path)
        ]
        guard let launchURL = comps.url else { return }
        NSWorkspace.shared.open(launchURL)
    }

    @objc private func openInTerminal(_ sender: AnyObject?) {
        let controller = FIFinderSyncController.default()
        let targetURL = controller.selectedItemURLs()?.first ?? controller.targetedURL()
        guard let url = targetURL else { return }
        var comps = URLComponents()
        comps.scheme = "xpy-minimal-right-click"
        comps.host = "terminal"
        comps.queryItems = [URLQueryItem(name: "path", value: url.path)]
        guard let launchURL = comps.url else { return }
        NSWorkspace.shared.open(launchURL)
    }

    @objc private func copyPath(_ sender: AnyObject?) {
        let controller = FIFinderSyncController.default()
        let selected = controller.selectedItemURLs() ?? []
        let output: String
        if !selected.isEmpty {
            output = selected.map { $0.path }.joined(separator: "\n")
        } else if let target = controller.targetedURL() {
            output = target.path
        } else {
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(output, forType: .string)
    }
}
