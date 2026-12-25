import Foundation

struct FileTemplate {
    let baseName: String
    let ext: String
    let content: String
}

enum TerminalAppKind: String, Equatable {
    case iterm2
    case terminal
}

struct ResolvedTerminal: Equatable {
    let kind: TerminalAppKind
    let appURL: URL
}

struct ResolvedCrossOverBottle: Equatable {
    let bottleDir: String
    let bottleName: String

    var bottlePath: String {
        (bottleDir as NSString).appendingPathComponent(bottleName)
    }
}

enum CoreLogic {
    static let templates: [String: FileTemplate] = [
        "json": FileTemplate(baseName: "untitled", ext: "json", content: "{\n}\n")
    ]

    static func resolveDirectory(
        forPath path: String,
        homeDir: String = NSHomeDirectory(),
        fileManager: FileManager = .default
    ) -> URL {
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: url.path, isDirectory: &isDir) {
            let isPackage = (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            if isDir.boolValue && !isPackage {
                return url
            }
            return url.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: homeDir)
    }

    static func uniqueDestinationURL(
        in dir: URL,
        originalName: String,
        isDirectory: Bool,
        fileManager: FileManager = .default
    ) -> URL {
        var candidate = dir.appendingPathComponent(originalName)
        if !fileManager.fileExists(atPath: candidate.path) {
            return candidate
        }

        let nsName = originalName as NSString
        let ext = isDirectory ? "" : nsName.pathExtension
        let stem = ext.isEmpty ? originalName : nsName.deletingPathExtension

        for i in 2...999 {
            let nextName = ext.isEmpty ? "\(stem) (\(i))" : "\(stem) (\(i)).\(ext)"
            candidate = dir.appendingPathComponent(nextName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        let ts = Int64(Date().timeIntervalSince1970)
        let fallbackName = ext.isEmpty ? "\(stem)_\(ts)" : "\(stem)_\(ts).\(ext)"
        return dir.appendingPathComponent(fallbackName)
    }

    static func resolveTerminalApp(
        homeDir: String = NSHomeDirectory(),
        appURLForBundleID: (String) -> URL?,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> ResolvedTerminal? {
        // 1. 优先查找 iTerm2
        if let url = appURLForBundleID("com.googlecode.iterm2"), fileExists(url.path) {
            return ResolvedTerminal(kind: .iterm2, appURL: url)
        }
        let itermCandidates = [
            "/Applications/iTerm.app",
            (homeDir as NSString).appendingPathComponent("Applications/iTerm.app")
        ]
        for path in itermCandidates where fileExists(path) {
            return ResolvedTerminal(kind: .iterm2, appURL: URL(fileURLWithPath: path))
        }

        // 2. 回退使用 macOS 系统自带「终端」
        if let url = appURLForBundleID("com.apple.Terminal"), fileExists(url.path) {
            return ResolvedTerminal(kind: .terminal, appURL: url)
        }
        let terminalCandidates = [
            "/System/Applications/Utilities/Terminal.app",
            "/Applications/Utilities/Terminal.app"
        ]
        for path in terminalCandidates where fileExists(path) {
            return ResolvedTerminal(kind: .terminal, appURL: URL(fileURLWithPath: path))
        }

        return nil
    }

    static func candidateCrossOverBottleDirs(
        configuredBottleDir: String?,
        homeDir: String = NSHomeDirectory()
    ) -> [String] {
        var rawCandidates: [String] = []
        if let configured = configuredBottleDir?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty {
            let expanded: String
            if configured == "~" {
                expanded = homeDir
            } else if configured.hasPrefix("~/") {
                expanded = (homeDir as NSString).appendingPathComponent(String(configured.dropFirst(2)))
            } else {
                expanded = configured
            }
            rawCandidates.append((expanded as NSString).standardizingPath)
        }
        rawCandidates.append(
            ((homeDir as NSString).appendingPathComponent("Library/Application Support/CrossOver/Bottles") as NSString).standardizingPath
        )
        rawCandidates.append(
            ((homeDir as NSString).appendingPathComponent("Documents") as NSString).standardizingPath
        )

        var seen: Set<String> = []
        var unique: [String] = []
        for dir in rawCandidates where !seen.contains(dir) {
            seen.insert(dir)
            unique.append(dir)
        }
        return unique
    }

    static func resolveCrossOverBottle(
        preferredBottle: String? = nil,
        configuredBottleDir: String? = nil,
        homeDir: String = NSHomeDirectory(),
        fileManager: FileManager = .default
    ) -> ResolvedCrossOverBottle? {
        let dirs = candidateCrossOverBottleDirs(configuredBottleDir: configuredBottleDir, homeDir: homeDir)

        func hasBottleConfig(in dir: String, name: String) -> Bool {
            let bottlePath = (dir as NSString).appendingPathComponent(name)
            let confPath = (bottlePath as NSString).appendingPathComponent("cxbottle.conf")
            return fileManager.fileExists(atPath: confPath)
        }

        // 1. 若显式指定了容器名，优先在候选目录中查找
        if let preferred = preferredBottle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preferred.isEmpty {
            for dir in dirs where hasBottleConfig(in: dir, name: preferred) {
                return ResolvedCrossOverBottle(bottleDir: dir, bottleName: preferred)
            }
        }

        // 2. 优先使用 Steam 容器
        for dir in dirs where hasBottleConfig(in: dir, name: "Steam") {
            return ResolvedCrossOverBottle(bottleDir: dir, bottleName: "Steam")
        }

        // 3. 自动选用找到的第一个有效容器（含 cxbottle.conf）
        for dir in dirs {
            guard let entries = try? fileManager.contentsOfDirectory(atPath: dir) else {
                continue
            }
            let sorted = entries.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            for entry in sorted where !entry.hasPrefix(".") {
                if hasBottleConfig(in: dir, name: entry) {
                    return ResolvedCrossOverBottle(bottleDir: dir, bottleName: entry)
                }
            }
        }

        return nil
    }
}
