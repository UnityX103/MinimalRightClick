import Foundation

private var failures = 0

private func expect(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        failures += 1
    } else {
        print("PASS: \(message)")
    }
}

private func runTerminalTests() {
    // 1. iTerm2 installed via Bundle ID
    let r1 = CoreLogic.resolveTerminalApp(
        homeDir: "/Users/tester",
        appURLForBundleID: { id in
            id == "com.googlecode.iterm2" ? URL(fileURLWithPath: "/Applications/iTerm.app") : nil
        },
        fileExists: { $0 == "/Applications/iTerm.app" || $0 == "/System/Applications/Utilities/Terminal.app" }
    )
    expect(r1 == ResolvedTerminal(kind: .iterm2, appURL: URL(fileURLWithPath: "/Applications/iTerm.app")),
           "iTerm2 via bundle ID is preferred")

    // 2. iTerm2 installed in ~/Applications/iTerm.app when bundle ID lookup returns nil
    let r2 = CoreLogic.resolveTerminalApp(
        homeDir: "/Users/tester",
        appURLForBundleID: { id in
            id == "com.apple.Terminal" ? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app") : nil
        },
        fileExists: {
            $0 == "/Users/tester/Applications/iTerm.app" || $0 == "/System/Applications/Utilities/Terminal.app"
        }
    )
    expect(r2 == ResolvedTerminal(kind: .iterm2, appURL: URL(fileURLWithPath: "/Users/tester/Applications/iTerm.app")),
           "iTerm2 in ~/Applications is detected before Terminal.app fallback")

    // 3. iTerm2 NOT installed -> automatic fallback to Terminal.app via bundle ID
    let r3 = CoreLogic.resolveTerminalApp(
        homeDir: "/Users/tester",
        appURLForBundleID: { id in
            id == "com.apple.Terminal" ? URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app") : nil
        },
        fileExists: { $0 == "/System/Applications/Utilities/Terminal.app" }
    )
    expect(r3 == ResolvedTerminal(kind: .terminal, appURL: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")),
           "Falls back to com.apple.Terminal when iTerm2 is absent")

    // 4. Stale iTerm2 LaunchServices entry (missing on disk) -> falls back to Terminal.app by path
    let r4 = CoreLogic.resolveTerminalApp(
        homeDir: "/Users/tester",
        appURLForBundleID: { id in
            id == "com.googlecode.iterm2" ? URL(fileURLWithPath: "/Applications/Deleted-iTerm.app") : nil
        },
        fileExists: { $0 == "/System/Applications/Utilities/Terminal.app" }
    )
    expect(r4 == ResolvedTerminal(kind: .terminal, appURL: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")),
           "Stale iTerm2 bundle path falls back to /System/Applications/Utilities/Terminal.app")
}

private func runDirectoryAndNamingTests() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("mrc-core-tests-\(UUID().uuidString)")
    try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmp) }

    // Directory -> itself
    let subDir = tmp.appendingPathComponent("folder")
    try fm.createDirectory(at: subDir, withIntermediateDirectories: true)
    expect(CoreLogic.resolveDirectory(forPath: subDir.path).standardizedFileURL == subDir.standardizedFileURL,
           "Folder path resolves to itself")

    // File -> parent directory
    let file = subDir.appendingPathComponent("sample.txt")
    try "hi".write(to: file, atomically: true, encoding: .utf8)
    expect(CoreLogic.resolveDirectory(forPath: file.path).standardizedFileURL == subDir.standardizedFileURL,
           "Regular file path resolves to parent directory")

    // .app package -> parent directory
    let fakeApp = subDir.appendingPathComponent("Demo.app")
    try fm.createDirectory(at: fakeApp, withIntermediateDirectories: true)
    expect(CoreLogic.resolveDirectory(forPath: fakeApp.path).standardizedFileURL == subDir.standardizedFileURL,
           ".app package resolves to parent directory")

    // Unique naming increment
    let first = CoreLogic.uniqueDestinationURL(in: tmp, originalName: "untitled.json", isDirectory: false)
    expect(first.lastPathComponent == "untitled.json", "First file is untitled.json")
    try "{}\n".write(to: first, atomically: true, encoding: .utf8)

    let second = CoreLogic.uniqueDestinationURL(in: tmp, originalName: "untitled.json", isDirectory: false)
    expect(second.lastPathComponent == "untitled (2).json", "Second file increments to untitled (2).json")
    try "{}\n".write(to: second, atomically: true, encoding: .utf8)

    let third = CoreLogic.uniqueDestinationURL(in: tmp, originalName: "untitled.json", isDirectory: false)
    expect(third.lastPathComponent == "untitled (3).json", "Third file increments to untitled (3).json")
}

private func runCrossOverBottleTests() throws {
    let fm = FileManager.default
    let fakeHome = fm.temporaryDirectory.appendingPathComponent("mrc-cx-tests-\(UUID().uuidString)")
    let defaultBottles = fakeHome.appendingPathComponent("Library/Application Support/CrossOver/Bottles")
    let docsDir = fakeHome.appendingPathComponent("Documents")
    let customDir = fakeHome.appendingPathComponent("CustomBottles")

    try fm.createDirectory(at: defaultBottles, withIntermediateDirectories: true)
    try fm.createDirectory(at: docsDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: customDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: fakeHome) }

    // 1. Empty -> nil
    let none = CoreLogic.resolveCrossOverBottle(configuredBottleDir: customDir.path, homeDir: fakeHome.path)
    expect(none == nil, "Returns nil when no valid CrossOver bottles exist")

    // 2. Non-bottle folder (missing cxbottle.conf) is ignored; valid non-Steam bottle is selected
    let invalidDir = docsDir.appendingPathComponent("RandomFolder")
    try fm.createDirectory(at: invalidDir, withIntermediateDirectories: true)
    let alphaBottle = defaultBottles.appendingPathComponent("Alpha")
    try fm.createDirectory(at: alphaBottle, withIntermediateDirectories: true)
    try "[Bottle]\n".write(to: alphaBottle.appendingPathComponent("cxbottle.conf"), atomically: true, encoding: .utf8)

    let fallbackBottle = CoreLogic.resolveCrossOverBottle(configuredBottleDir: customDir.path, homeDir: fakeHome.path)
    expect(fallbackBottle?.bottleName == "Alpha" && fallbackBottle?.bottleDir == defaultBottles.path,
           "Falls back to first valid bottle with cxbottle.conf when Steam is absent")

    // 3. Steam bottle in ~/Documents takes priority over Alpha
    let steamBottle = docsDir.appendingPathComponent("Steam")
    try fm.createDirectory(at: steamBottle, withIntermediateDirectories: true)
    try "[Bottle]\n".write(to: steamBottle.appendingPathComponent("cxbottle.conf"), atomically: true, encoding: .utf8)

    let steamPicked = CoreLogic.resolveCrossOverBottle(configuredBottleDir: customDir.path, homeDir: fakeHome.path)
    expect(steamPicked?.bottleName == "Steam" && steamPicked?.bottleDir == docsDir.path,
           "Prefers Steam bottle when present in ~/Documents")

    // 4. Configured BottleDir Steam takes priority over ~/Documents Steam
    let customSteam = customDir.appendingPathComponent("Steam")
    try fm.createDirectory(at: customSteam, withIntermediateDirectories: true)
    try "[Bottle]\n".write(to: customSteam.appendingPathComponent("cxbottle.conf"), atomically: true, encoding: .utf8)

    let customPicked = CoreLogic.resolveCrossOverBottle(configuredBottleDir: customDir.path, homeDir: fakeHome.path)
    expect(customPicked?.bottleName == "Steam" && customPicked?.bottleDir == customDir.path,
           "Prefers configured BottleDir over default paths")
}

@main
struct CoreLogicTests {
    static func main() {
        runTerminalTests()
        do {
            try runDirectoryAndNamingTests()
            try runCrossOverBottleTests()
        } catch {
            fputs("FAIL: unexpected error: \(error)\n", stderr)
            failures += 1
        }
        if failures > 0 {
            fputs("Total failures: \(failures)\n", stderr)
            exit(1)
        }
        print("ALL CORE LOGIC TESTS PASSED")
    }
}
