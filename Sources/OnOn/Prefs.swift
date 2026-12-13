import AppKit
import Carbon
import ServiceManagement

/// A global keyboard shortcut (Carbon key code + modifiers). Key codes are layout-independent,
/// so a shortcut recorded on an Arabic layout still shows and works as its Latin key.
struct Shortcut: Codable, Equatable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32

    static func make(_ key: UInt32, _ mods: UInt32) -> Shortcut { Shortcut(keyCode: key, modifiers: mods) }

    init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }

    init(event e: NSEvent) {
        keyCode = UInt32(e.keyCode)
        var m: UInt32 = 0
        let f = e.modifierFlags
        if f.contains(.command) { m |= UInt32(cmdKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        modifiers = m
    }

    var modifierFlags: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        return f
    }

    var keyName: String { Shortcut.names[keyCode] ?? "#\(keyCode)" }

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyName
    }

    static let fKeys: Set<UInt32> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113]

    static let names: [UInt32: String] = {
        var d: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q",
            13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
            24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I",
            35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
            47: ".", 50: "`", 49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        let f: [(UInt32, Int)] = [(122, 1), (120, 2), (99, 3), (118, 4), (96, 5), (97, 6), (98, 7), (100, 8),
                                  (101, 9), (109, 10), (103, 11), (111, 12), (105, 13), (107, 14), (113, 15)]
        for (k, n) in f { d[k] = "F\(n)" }
        return d
    }()
}

/// Per-app settings: its own pin shortcut, auto-pin, and "pause all pins while this app is in front".
struct AppRule: Codable, Identifiable, Equatable {
    var id: String { bundleID }
    var bundleID: String
    var name: String
    var path: String
    var hotkey: Shortcut?
    var autoPin = false
    var pauseWhenActive = false
}

final class Prefs: ObservableObject {
    static let shared = Prefs()

    private struct Stored: Codable {
        var toggleKey: Shortcut?
        var ghostKey: Shortcut?
        var hideKey: Shortcut?
        var unpinAllKey: Shortcut?
        var videoKey: Shortcut?
        var videoKeyCleared: Bool?
        var rules: [AppRule]
        var fps: Int
        var followSpaces: Bool
        var ghostOpacity: Double
        var glow: Bool
    }

    private static let ctrlOpt = UInt32(controlKey | optionKey)

    @Published var toggleKey: Shortcut? { didSet { save(hotkeys: true) } }
    @Published var ghostKey: Shortcut? { didSet { save(hotkeys: true) } }
    @Published var hideKey: Shortcut? { didSet { save(hotkeys: true) } }
    @Published var unpinAllKey: Shortcut? { didSet { save(hotkeys: true) } }
    @Published var videoKey: Shortcut? { didSet { save(hotkeys: true) } }
    @Published var rules: [AppRule] { didSet { save(hotkeys: oldValue.map(\.hotkey) != rules.map(\.hotkey)) } }
    @Published var fps: Int { didSet { save(looks: true) } }
    @Published var followSpaces: Bool { didSet { save() } }
    @Published var ghostOpacity: Double { didSet { save(looks: true) } }
    @Published var glow: Bool { didSet { save(looks: true) } }

    private init() {
        let s = UserDefaults.standard.data(forKey: "prefs").flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
            ?? Stored(toggleKey: .make(35, Prefs.ctrlOpt),     // ⌃⌥P
                      ghostKey: .make(5, Prefs.ctrlOpt),       // ⌃⌥G
                      hideKey: .make(4, Prefs.ctrlOpt),        // ⌃⌥H
                      unpinAllKey: .make(32, Prefs.ctrlOpt),   // ⌃⌥U
                      videoKey: .make(9, Prefs.ctrlOpt),       // ⌃⌥V
                      videoKeyCleared: false,
                      rules: [], fps: 30, followSpaces: true, ghostOpacity: 0.5, glow: true)
        toggleKey = s.toggleKey
        ghostKey = s.ghostKey
        hideKey = s.hideKey
        unpinAllKey = s.unpinAllKey
        videoKey = s.videoKey ?? (s.videoKeyCleared == true ? nil : .make(9, Prefs.ctrlOpt))
        rules = s.rules
        fps = s.fps
        followSpaces = s.followSpaces
        ghostOpacity = s.ghostOpacity
        glow = s.glow
    }

    private func save(hotkeys: Bool = false, looks: Bool = false) {
        let s = Stored(toggleKey: toggleKey, ghostKey: ghostKey, hideKey: hideKey, unpinAllKey: unpinAllKey,
                       videoKey: videoKey, videoKeyCleared: videoKey == nil,
                       rules: rules, fps: fps, followSpaces: followSpaces, ghostOpacity: ghostOpacity, glow: glow)
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: "prefs") }
        if hotkeys && !HotkeyCenter.shared.recording { PinManager.shared.reloadHotkeys() }
        if looks { PinManager.shared.applyLooks() }
    }

    func addApp(at url: URL) {
        guard let b = Bundle(url: url), let id = b.bundleIdentifier, !rules.contains(where: { $0.bundleID == id }) else { return }
        rules.append(AppRule(bundleID: id, name: FileManager.default.displayName(atPath: url.path)
                                .replacingOccurrences(of: ".app", with: ""), path: url.path))
    }

    var openAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() } }
            objectWillChange.send()
        }
    }
}

/// Global hotkeys through Carbon's RegisterEventHotKey (needs no permission).
final class HotkeyCenter {
    static let shared = HotkeyCenter()
    /// True while a shortcut recorder is listening, so existing hotkeys don't fire or get re-registered.
    var recording = false
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1

    private init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { HotkeyCenter.shared.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func removeAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
    }

    @discardableResult
    func register(_ s: Shortcut, action: @escaping () -> Void) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(s.keyCode, s.modifiers, EventHotKeyID(signature: OSType(0x4F6E_4F6E), id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        actions[id] = action
        return true
    }
}
