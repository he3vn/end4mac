import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let shared = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = shared
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        GlassFont.registerBundledFonts()
        installEditMenu()
        _ = SystemMonitor.shared
        ShellWindowManager.shared.start()
        // If Automatic was left on, sync with the system appearance and the
        // current wallpaper right away.
        ShellState.shared.applyAutomaticTheme()
        // Per-app audio mixer for the Sound popup's Apps card (macOS 14.2+).
        AudioMixer.shared.start()
        if CommandLine.arguments.contains("--test-notification") {
            // Developer hook used to verify the notification card visually.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                ShellState.shared.showToast(
                    title: "Starting recording",
                    subtitle: "recording_2026-07-22_23.33.06.mp4",
                    icon: "record.circle.fill"
                )
            }
        }
        if let idx = CommandLine.arguments.firstIndex(of: "--test-popup"),
           idx + 1 < CommandLine.arguments.count,
           let kind = BarPopupKind(rawValue: CommandLine.arguments[idx + 1]) {
            // Developer hook used to verify each bar dropdown visually.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
                BarPopupController.shared.show(kind)
            }
        }
        if CommandLine.arguments.contains("--test-arrange-bar") {
            // Developer hook used to verify Arrange mode's bar highlight visually.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                ShellState.shared.isArrangingBar = true
            }
        }
        if let idx = CommandLine.arguments.firstIndex(of: "--test-open-app"),
           idx + 1 < CommandLine.arguments.count {
            // Developer hook: exercise the bar's Dock-style app switching.
            let bundleID = CommandLine.arguments[idx + 1]
            let name = NSWorkspace.shared.runningApplications
                .first(where: { $0.bundleIdentifier == bundleID })?.localizedName ?? bundleID
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                ShortcutApp.open(BarShortcut(kind: .app, bundleID: bundleID, name: name))
            }
        }
        if CommandLine.arguments.contains("--test-focus") {
            // Developer hook that starts a focus session for screenshots.
            FocusTimerController.shared.start()
        }
        if CommandLine.arguments.contains("--test-desktop-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                DesktopMenuController.shared.show(at: nil)
            }
        }
        if let idx = CommandLine.arguments.firstIndex(of: "--test-preset"),
           idx + 1 < CommandLine.arguments.count {
            let presetID = CommandLine.arguments[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                if let p = ShellState.shared.presets.first(where: { $0.id == presetID }) {
                    ShellState.shared.applyPreset(p)
                }
            }
        }
        if CommandLine.arguments.contains("--show-settings") {
            if let idx = CommandLine.arguments.firstIndex(of: "--settings-tab"),
               idx + 1 < CommandLine.arguments.count,
               let tab = SettingsTab(rawValue: CommandLine.arguments[idx + 1]) {
                ShellState.shared.selectedSettingsTab = tab
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                ShellState.shared.showSettingsWindow = true
            }
            if CommandLine.arguments.contains("--debug-key") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    let w = NSApp.keyWindow
                    let msg = "KEYWINDOW isKey=\(w?.isKeyWindow ?? false) canBecomeKey=\(w?.canBecomeKey ?? false) class=\(String(describing: type(of: w)))\n"
                    FileHandle.standardError.write(Data(msg.utf8))
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Never pop open a settings window when the app is reopened/relaunched.
        false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Accessory apps don't get a default menu bar, so Cmd+C / Cmd+V / Cmd+X /
    /// Cmd+A stop working inside text fields unless we install an Edit menu.
    private func installEditMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit End4Mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }
}
