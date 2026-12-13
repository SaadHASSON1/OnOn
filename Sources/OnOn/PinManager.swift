import AppKit

/// Owns every pinned window: decides when each mirror shows, follows window moves, runs hotkeys and app rules.
final class PinManager {
    static let shared = PinManager()

    private(set) var pins: [PinnedWindow] = []
    var hiddenAll = false { didSet { refresh(); changed() } }
    var onChange: (() -> Void)?

    private var timer: Timer?
    private var dismissedAuto = Set<CGWindowID>()

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.processIdentifier != Windows.ownPID {
                Windows.lastFrontPID = app.processIdentifier
            }
            self?.refresh()
            self?.refreshSoon()
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        Windows.lastFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        reloadHotkeys()
        let rules = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.autoPinTick() }
        RunLoop.main.add(rules, forMode: .common)
    }

    func changed() { onChange?() }

    // MARK: Pinning

    func pin(_ info: WinInfo, auto: Bool = false) {
        guard pins.first(where: { $0.windowID == info.id }) == nil else { return }
        onLog("pin \(info.id) \(info.owner) \(info.bounds)")
        let p = PinnedWindow(info: info)
        p.autoPinned = auto
        p.onClosed = { [weak self] in self?.unpin($0, byUser: false) }
        pins.append(p)
        ensureTimer()
        changed()
        Task { @MainActor in
            do {
                try await p.start()
                self.refresh()
            } catch {
                onLog("pin failed \(error)")
                self.unpin(p, byUser: false)
                if !auto { self.reportFailure(error) }
            }
        }
    }

    func unpin(_ p: PinnedWindow, byUser: Bool = true) {
        if byUser && p.autoPinned { dismissedAuto.insert(p.windowID) }
        p.stop()
        pins.removeAll { $0 === p }
        if pins.isEmpty { timer?.invalidate(); timer = nil }
        changed()
    }

    func unpinAll() { pins.forEach { unpin($0) } }

    /// The one toggle: unpins the mirror under the pointer or the focused window if pinned, else pins the focused window.
    func toggleFront() {
        let mouse = NSEvent.mouseLocation
        if let p = pins.last(where: { $0.mirrorShown && $0.panel.frame.contains(mouse) }) { unpin(p); return }
        guard let w = Windows.focusedWindow() else { NSSound.beep(); return }
        if let p = pins.first(where: { $0.windowID == w.id }) { unpin(p) } else { pin(w) }
    }

    func toggleGhost() {
        guard !pins.isEmpty else { NSSound.beep(); return }
        let on = !pins.allSatisfy(\.ghost)
        pins.forEach { $0.ghost = on }
    }

    /// Per-app shortcut: unpins the app's windows if pinned; otherwise pins its top window, opening the app if needed.
    func toggleApp(bundleID: String) {
        let appPins = pins.filter { $0.bundleID == bundleID }
        if !appPins.isEmpty { appPins.forEach { unpin($0) }; return }

        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            if app.isHidden { app.unhide() }
            if let w = Windows.topWindow(of: app.processIdentifier) { pin(w); return }
            AX.bringToFront(pid: app.processIdentifier, window: nil)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let cfg = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
        } else { NSSound.beep(); return }
        waitForWindow(bundleID: bundleID, triesLeft: 40)
    }

    private func waitForWindow(bundleID: String, triesLeft: Int) {
        guard triesLeft > 0 else { onLog("no window for \(bundleID)"); NSSound.beep(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self else { return }
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
               let w = Windows.topWindow(of: app.processIdentifier) {
                self.pin(w)
            } else {
                self.waitForWindow(bundleID: bundleID, triesLeft: triesLeft - 1)
            }
        }
    }

    private func reportFailure(_ error: Error) {
        if !Permissions.screen {
            SettingsWindow.show(tab: .permissions)
            return
        }
        let a = NSAlert()
        a.messageText = "ما قدرت ثبّت النافذة"
        a.informativeText = error.localizedDescription
        NSApp.activate()
        a.runModal()
    }

    // MARK: Tracking

    private func ensureTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.refresh() }
    }

    /// Shows a pin's mirror only while something covers its real window; keeps the mirror glued to the window.
    func refresh() {
        guard !pins.isEmpty else { return }
        let list = Windows.onScreen()
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let paused = hiddenAll || (frontBundle.map { b in Prefs.shared.rules.contains { $0.bundleID == b && $0.pauseWhenActive } } ?? false)

        for p in pins {
            if paused { p.setMirror(false); p.setGlow(false); continue }
            if let idx = list.firstIndex(where: { $0.id == p.windowID }) {
                let w = list[idx]
                if !w.title.isEmpty { p.title = w.title }
                p.updateFrame(w.bounds)
                let covered = list[..<idx].contains { o in
                    // Ignore OnOn itself and the pinned app's own helper windows (toolbars, title-bar accessories).
                    guard o.pid != Windows.ownPID, o.pid != p.pid, o.layer >= 0, o.layer < 20, o.alpha > 0.05 else { return false }
                    let i = o.bounds.intersection(w.bounds)
                    return !i.isNull && i.width > 3 && i.height > 3
                }
                p.setMirror(covered)
                p.setGlow(true)
            } else {
                // Not on this screen right now: closed, quit, hidden, minimized, or on another Space.
                guard Windows.info(p.windowID) != nil,
                      let app = NSRunningApplication(processIdentifier: p.pid), !app.isTerminated else {
                    unpin(p, byUser: false); continue
                }
                let minimized = p.ax.map(AX.isMinimized) ?? false
                let follow = Prefs.shared.followSpaces && !app.isHidden && !minimized && !Windows.fillsScreen(p.frame)
                p.setMirror(follow)
                p.setGlow(follow)
            }
        }
    }

    // MARK: App rules

    private func autoPinTick() {
        for rule in Prefs.shared.rules where rule.autoPin {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: rule.bundleID) {
                guard !pins.contains(where: { $0.pid == app.processIdentifier }),
                      let w = Windows.topWindow(of: app.processIdentifier),
                      !dismissedAuto.contains(w.id) else { continue }
                pin(w, auto: true)
            }
        }
    }

    func reloadHotkeys() {
        let hk = HotkeyCenter.shared
        hk.removeAll()
        let p = Prefs.shared
        if let s = p.toggleKey { hk.register(s) { [weak self] in self?.toggleFront() } }
        if let s = p.ghostKey { hk.register(s) { [weak self] in self?.toggleGhost() } }
        if let s = p.hideKey { hk.register(s) { [weak self] in self?.hiddenAll.toggle() } }
        if let s = p.videoKey { hk.register(s) { PlayerManager.shared.floatVideo() } }
        if let s = p.unpinAllKey { hk.register(s) { [weak self] in self?.unpinAll() } }
        for r in p.rules {
            guard let s = r.hotkey else { continue }
            let id = r.bundleID
            hk.register(s) { [weak self] in self?.toggleApp(bundleID: id) }
        }
    }

    func applyLooks() { pins.forEach { $0.applyLook(); $0.refreshFrameRate() }; refresh() }
}
