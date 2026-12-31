import AppKit

signal(SIGPIPE, SIG_IGN)

if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        installEditMenu()
        #if DEV
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot") { Snapshot.run(to: CommandLine.arguments[i + 1]); return }
        if CommandLine.arguments.contains("--livetest") { LiveTest.run(); return }
        #endif
        Permission.shared.start()
        Media.shared.start()
        SystemControls.shared.watchPower()
        Clipboard.shared.start()
        Claude.shared.start()
        Notches.shared.start()
        Agenda.shared.refresh() // only reads what is already allowed; the meeting countdown needs it
        Shots.shared.update()
        CodeAlerts.shared.update()
        Snapper.shared.update()
        Devices.shared.start()
        Updates.shared.start()
        if !Settings.shared.toured {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Notches.shared.openHere() }
        } else if Permission.shared.lost {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { if Permission.shared.lost { Activities.shared.show(.message(icon: "hand.raised.fill", text: "Erişilebilirlik iznini yenile"), for: 6) } }
        }
    }

    // Opening the app again, from Finder or Spotlight, shows Settings.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { SettingsWindow.show(); return false }

    // centik://ac/pano opens a tab, for Shortcuts and launchers.
    func application(_ a: NSApplication, open urls: [URL]) {
        guard let u = urls.first else { return }
        if u.host == "ayarlar" { SettingsWindow.show(); return }
        if u.host == "ara" { Notches.shared.present(.search); return }
        if u.host == "not" { Notches.shared.present(.note); return }
        let names: [String: Tab] = ["bugun": .today, "raf": .shelf, "muzik": .media, "pano": .clipboard, "kontroller": .controls, "claude": .claude]
        if let t = names[u.lastPathComponent] { Settings.shared.lastTab = t }
        if Notches.shared.current == nil { Notches.shared.openHere() }
    }

    func applicationWillTerminate(_ n: Notification) { Media.shared.stop() }

    /// Without a menu, ⌘C, ⌘V and ⌘A would not work in text fields.
    private func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(), app = NSMenu()
        app.addItem(withTitle: "Ayarlar…", action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: "Pencereyi Kapat", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: "Çentuğum'dan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)
        let editItem = NSMenuItem(), edit = NSMenu(title: "Düzen")
        edit.addItem(withTitle: "Geri Al", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tümünü Seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
    @objc private func showSettings() { SettingsWindow.show() }
}

let delegate = AppDelegate()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
