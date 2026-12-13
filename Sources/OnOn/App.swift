import AppKit

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ n: Notification) {
        onLog("launch screen=\(Permissions.screen) ax=\(Permissions.accessibility)")
        PinManager.shared.start()
        statusBar = StatusBarController()
        if !Permissions.allGranted { SettingsWindow.show(tab: .permissions) }
    }

    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach(URLCommands.handle) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        SettingsWindow.show()
        return false
    }

    func applicationWillTerminate(_ n: Notification) { PinManager.shared.unpinAll() }
}

/// onon:// commands, for Raycast, Alfred, Shortcuts or Terminal (`open onon://toggle`).
enum URLCommands {
    static func handle(_ url: URL) {
        onLog("url \(url)")
        guard url.scheme == "onon" else { return }
        let m = PinManager.shared
        switch url.host {
        case "toggle": m.toggleFront()
        case "ghost": m.toggleGhost()
        case "hide": m.hiddenAll.toggle()
        case "unpin-all": m.unpinAll()
        case "app":
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            if let b = q?.first(where: { $0.name == "bundle" })?.value { m.toggleApp(bundleID: b) }
        case "video": PlayerManager.shared.floatVideo()
        case "open":
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            if let s = q?.first(where: { $0.name == "url" })?.value, let u = URL(string: s) {
                PlayerManager.shared.open(Browser.playerURL(for: u, time: nil))
            }
        case "settings": SettingsWindow.show()
        default: NSSound.beep()
        }
    }
}

final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    override init() {
        super.init()
        menu.delegate = self
        item.menu = menu
        PinManager.shared.onChange = { [weak self] in self?.updateIcon() }
        updateIcon()
    }

    private func updateIcon() {
        let m = PinManager.shared
        let name = (m.pins.isEmpty && PlayerManager.shared.players.isEmpty) ? "pin" : (m.hiddenAll ? "pin.slash" : "pin.fill")
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "OnOn")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.title = m.pins.count > 1 ? " \(m.pins.count)" : ""
        item.button?.imagePosition = .imageLeading
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = PinManager.shared
        let p = Prefs.shared

        menu.addItem(withShortcut(ActionItem("ثبّت / فك تثبيت النافذة الحالية") { m.toggleFront() }, p.toggleKey))

        menu.addItem(withShortcut(ActionItem("عوّم الفيديو (مشغّل عائم)") { PlayerManager.shared.floatVideo() }, p.videoKey))

        let pick = NSMenuItem(title: "ثبّت نافذة", action: nil, keyEquivalent: "")
        pick.submenu = windowPicker()
        menu.addItem(pick)

        if !m.pins.isEmpty {
            menu.addItem(.separator())
            let h = NSMenuItem(title: "المثبّتة", action: nil, keyEquivalent: "")
            h.isEnabled = false
            menu.addItem(h)
            for pin in m.pins {
                let it = NSMenuItem(title: pin.displayName, action: nil, keyEquivalent: "")
                it.image = appIcon(pid: pin.pid)
                if pin.ghost { it.state = .mixed }
                it.submenu = pin.makeMenu()
                menu.addItem(it)
            }
            menu.addItem(.separator())
            menu.addItem(withShortcut(ActionItem("وضع الشبح للكل") { m.toggleGhost() }, p.ghostKey))
            let hide = withShortcut(ActionItem("خبّي كل المثبّتات مؤقتاً") { m.hiddenAll.toggle() }, p.hideKey)
            hide.state = m.hiddenAll ? .on : .off
            menu.addItem(hide)
            menu.addItem(withShortcut(ActionItem("فك تثبيت الكل") { m.unpinAll() }, p.unpinAllKey))
        }

        let players = PlayerManager.shared.players
        if !players.isEmpty {
            menu.addItem(.separator())
            let h = NSMenuItem(title: "المشغّلات العائمة", action: nil, keyEquivalent: "")
            h.isEnabled = false
            menu.addItem(h)
            for pl in players {
                let t = pl.panel.title
                menu.addItem(ActionItem("✕  " + (t.count > 44 ? String(t.prefix(43)) + "…" : t)) { pl.close() })
            }
        }

        menu.addItem(.separator())
        if !Permissions.allGranted {
            menu.addItem(ActionItem("⚠︎ في أذونات ناقصة…") { SettingsWindow.show(tab: .permissions) })
        }
        menu.addItem(ActionItem("الإعدادات…") { SettingsWindow.show() })
        menu.addItem(ActionItem("اختصارات التطبيقات…") { SettingsWindow.show(tab: .apps) })
        menu.addItem(ActionItem("إنهاء OnOn") { NSApp.terminate(nil) })
    }

    private func windowPicker() -> NSMenu {
        let sub = NSMenu()
        let m = PinManager.shared
        let wins = Windows.pinnable()
        var order: [pid_t] = []
        var byApp: [pid_t: [WinInfo]] = [:]
        for w in wins {
            if byApp[w.pid] == nil { order.append(w.pid) }
            byApp[w.pid, default: []].append(w)
        }
        if wins.isEmpty {
            let e = NSMenuItem(title: Permissions.screen ? "ما في نوافذ" : "بدها صلاحية تسجيل الشاشة", action: nil, keyEquivalent: "")
            e.isEnabled = false
            sub.addItem(e)
        }
        for pid in order {
            let app = NSRunningApplication(processIdentifier: pid)
            let h = NSMenuItem(title: app?.localizedName ?? byApp[pid]![0].owner, action: nil, keyEquivalent: "")
            h.image = appIcon(pid: pid)
            h.isEnabled = false
            sub.addItem(h)
            for w in byApp[pid]! {
                let pinned = m.pins.first { $0.windowID == w.id }
                let title = w.title.isEmpty ? "نافذة \(Int(w.bounds.width))×\(Int(w.bounds.height))" : w.title
                let it = ActionItem("    " + (title.count > 50 ? String(title.prefix(49)) + "…" : title)) {
                    if let pinned { m.unpin(pinned) } else { m.pin(w) }
                }
                it.state = pinned != nil ? .on : .off
                sub.addItem(it)
            }
        }
        return sub
    }

    private func appIcon(pid: pid_t) -> NSImage? {
        guard let icon = NSRunningApplication(processIdentifier: pid)?.icon?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    /// Shows the global shortcut next to the item (display only; the hotkey itself is global).
    private func withShortcut(_ item: NSMenuItem, _ s: Shortcut?) -> NSMenuItem {
        guard let s, s.keyName.count == 1 else { return item }
        item.keyEquivalent = s.keyName.lowercased()
        item.keyEquivalentModifierMask = s.modifierFlags
        return item
    }
}
