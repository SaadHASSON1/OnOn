import AppKit
import ApplicationServices

/// One entry of the window server's window list. `bounds` is in global CG coordinates (top-left origin).
struct WinInfo {
    let id: CGWindowID
    let pid: pid_t
    let owner: String
    let title: String
    let bounds: CGRect
    let layer: Int
    let alpha: Double
}

enum Windows {
    static let ownPID = getpid()
    /// The last app other than OnOn that was in front (used when OnOn itself is active, e.g. from a URL command).
    static var lastFrontPID: pid_t?

    /// On-screen windows, front to back.
    static func onScreen() -> [WinInfo] {
        parse(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID))
    }

    static func info(_ id: CGWindowID) -> WinInfo? {
        parse(CGWindowListCopyWindowInfo(.optionIncludingWindow, id)).first { $0.id == id }
    }

    private static func parse(_ raw: CFArray?) -> [WinInfo] {
        guard let arr = raw as? [[String: Any]] else { return [] }
        return arr.compactMap { d in
            guard let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t,
                  let bd = d[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bd) else { return nil }
            return WinInfo(id: id, pid: pid,
                           owner: d[kCGWindowOwnerName as String] as? String ?? "",
                           title: d[kCGWindowName as String] as? String ?? "",
                           bounds: rect,
                           layer: d[kCGWindowLayer as String] as? Int ?? 0,
                           alpha: d[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    /// A regular app window (not the menu bar, Dock, wallpaper, tooltips or OnOn's own windows).
    static func isNormal(_ w: WinInfo) -> Bool {
        w.layer == 0 && w.pid != ownPID && w.alpha > 0.05 && w.bounds.width >= 80 && w.bounds.height >= 60
            && NSRunningApplication(processIdentifier: w.pid)?.activationPolicy != .prohibited
    }

    static func pinnable() -> [WinInfo] { onScreen().filter(isNormal) }

    static func topWindow(of pid: pid_t) -> WinInfo? { pinnable().first { $0.pid == pid } }

    /// The focused window of the frontmost app (or of the last app in front, if OnOn is active).
    static func focusedWindow() -> WinInfo? {
        var pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if pid == ownPID || pid == nil { pid = lastFrontPID }
        guard let pid else { return nil }
        if let id = AX.focusedWindowID(pid: pid), let w = info(id), isNormal(w) { return w }
        return topWindow(of: pid)
    }

    /// CG (top-left origin) rect → Cocoa (bottom-left origin) rect.
    static func cocoaRect(_ r: CGRect) -> NSRect {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    static func cgPoint(fromCocoa p: NSPoint) -> CGPoint {
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: p.x, y: h - p.y)
    }

    /// True when the rect fills (almost) a whole screen — e.g. a full-screen app.
    static func fillsScreen(_ r: CGRect) -> Bool {
        let c = cocoaRect(r)
        return NSScreen.screens.contains { s in
            let i = s.frame.intersection(c)
            return i.width * i.height >= s.frame.width * s.frame.height * 0.95
        }
    }
}

@_silgen_name("_AXUIElementGetWindow") @discardableResult
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Accessibility helpers to find, raise and move other apps' windows.
enum AX {
    static func attr(_ el: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    static func windowID(_ el: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(el, &id) == .success && id != 0 ? id : nil
    }

    static func focusedWindowID(pid: pid_t) -> CGWindowID? {
        let app = AXUIElementCreateApplication(pid)
        guard let w = attr(app, kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
        return windowID(w as! AXUIElement)
    }

    static func window(pid: pid_t, id: CGWindowID) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        guard let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return wins.first { windowID($0) == id }
    }

    static func isMinimized(_ el: AXUIElement) -> Bool { (attr(el, kAXMinimizedAttribute) as? Bool) ?? false }

    /// Brings a window and its app to the front, like clicking it.
    static func bringToFront(pid: pid_t, window: AXUIElement?) {
        if let w = window {
            AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    static func move(_ w: AXUIElement, to p: CGPoint) {
        var pt = p
        if let v = AXValueCreate(.cgPoint, &pt) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
    }
}

enum Permissions {
    static var screen: Bool { CGPreflightScreenCaptureAccess() }
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var allGranted: Bool { screen && accessibility }

    static func requestScreen() { CGRequestScreenCaptureAccess() }
    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
    static func openScreenSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
