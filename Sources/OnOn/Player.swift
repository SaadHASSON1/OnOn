import AppKit
import WebKit

/// OnOn's own floating video player: a real always-on-top window (not a mirror), so the video keeps
/// playing while you work in another app, and you can click, scroll and type in it directly.
final class FloatingPlayer: NSObject, NSWindowDelegate {
    let panel: PlayerPanel
    let web: WKWebView
    let source: URL

    init(url: URL, title: String?) {
        source = url
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()          // remembers sign-ins between videos
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.isElementFullscreenEnabled = true
        cfg.userContentController.addUserScript(WKUserScript(source: FloatingPlayer.youtubeVideoOnly,
                                                             injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        web = WKWebView(frame: .zero, configuration: cfg)
        web.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        web.allowsBackForwardNavigationGestures = true

        panel = PlayerPanel(contentRect: FloatingPlayer.nextFrame(),
                            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init()
        panel.title = title ?? url.host ?? "OnOn"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.contentMinSize = NSSize(width: 220, height: 130)
        panel.backgroundColor = .black
        panel.contentView = web
        panel.delegate = self
        panel.player = self
        web.load(URLRequest(url: url))
        panel.orderFrontRegardless()
    }

    /// On YouTube watch pages: hide everything but the player and let it fill the window.
    static let youtubeVideoOnly = """
    (function(){
      if (!location.hostname.endsWith('youtube.com')) return;
      var css = `
        #masthead-container, #secondary, #below, #related, #comments, #chat, tp-yt-app-drawer,
        ytd-mini-guide-renderer, #guide, ytd-watch-metadata { display:none !important; }
        html, body, ytd-app { overflow:hidden !important; background:#000 !important; }
        ytd-app { --ytd-masthead-height:0px !important; }
        #page-manager { margin-top:0 !important; }
        ytd-watch-flexy #full-bleed-container, ytd-watch-flexy #player-container-outer,
        ytd-watch-flexy #player-container-inner, ytd-watch-flexy #player-container,
        ytd-watch-flexy #player, ytd-watch-flexy #ytd-player, ytd-watch-flexy #movie_player {
          position:fixed !important; inset:0 !important; width:100vw !important; height:100vh !important;
          max-width:none !important; max-height:none !important; min-height:0 !important;
          padding:0 !important; margin:0 !important; z-index:9999 !important; }
        ytd-watch-flexy #movie_player .html5-video-container {
          position:absolute !important; inset:0 !important; width:100% !important; height:100% !important; }
        ytd-watch-flexy #movie_player video.html5-main-video { position:absolute !important;
          width:100% !important; height:100% !important; left:0 !important; top:0 !important;
          object-fit:contain !important; }`;
      var st = document.createElement('style'); st.textContent = css;
      (document.head || document.documentElement).appendChild(st);
      var n = 0, t = setInterval(function(){ window.dispatchEvent(new Event('resize')); if (++n > 20) clearInterval(t); }, 500);
      window.addEventListener('resize', function(){});
    })();
    """

    /// Bottom-right corner of the main screen, cascading for each extra player.
    private static func nextFrame() -> NSRect {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let w: CGFloat = 480, h: CGFloat = 270
        let n = CGFloat(PlayerManager.shared.players.count)
        return NSRect(x: vf.maxX - w - 20 - n * 24, y: vf.minY + 20 + n * 24, width: w, height: h)
    }

    func close() { panel.close() }

    func windowWillClose(_ n: Notification) {
        web.pauseAllMediaPlayback()
        web.loadHTMLString("", baseURL: nil)
        PlayerManager.shared.remove(self)
    }
}

final class PlayerPanel: NSPanel {
    weak var player: FloatingPlayer?
    override var canBecomeKey: Bool { true }

    /// ⌥ + scroll anywhere on the player changes its transparency.
    override func sendEvent(_ e: NSEvent) {
        if e.type == .scrollWheel && e.modifierFlags.contains(.option) {
            let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 300 : e.scrollingDeltaY / 20
            alphaValue = min(1, max(0.15, alphaValue + d))
            return
        }
        super.sendEvent(e)
    }
}

final class PlayerManager {
    static let shared = PlayerManager()
    private(set) var players: [FloatingPlayer] = []

    func open(_ url: URL, title: String? = nil) {
        let p = FloatingPlayer(url: url, title: title)
        players.append(p)
        PinManager.shared.changed()
    }

    func remove(_ p: FloatingPlayer) {
        players.removeAll { $0 === p }
        PinManager.shared.changed()
    }

    func closeAll() { players.forEach { $0.close() } }

    /// ⌃⌥V: takes the video from the browser in front (URL + current time), pauses it there,
    /// and plays it on in a floating player. With no browser in front, asks for a link.
    func floatVideo() {
        var pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if pid == Windows.ownPID { pid = Windows.lastFrontPID }
        let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }

        if let id = app?.bundleIdentifier, Browser.isSupported(id) {
            guard let grab = Browser.grab(bundleID: id) else {
                askForLink(note: "ما قدرت اقرأ الرابط من \(app?.localizedName ?? "المتصفح"). إذا طلب منك الماك تسمح لـ OnOn يتحكّم فيه، اسمح وجرّب كمان مرة.")
                return
            }
            // The browser window isn't needed as a mirror any more.
            if let p = PinManager.shared.pins.first(where: { $0.pid == pid }) { PinManager.shared.unpin(p) }
            open(Browser.playerURL(for: grab.url, time: grab.time), title: grab.title)
            if !grab.paused { Browser.tipAboutJavaScript(appName: app?.localizedName ?? "") }
            return
        }
        askForLink(note: nil)
    }

    private func askForLink(note: String?) {
        let a = NSAlert()
        a.messageText = "عوّم فيديو أو صفحة"
        a.informativeText = (note.map { $0 + "\n\n" } ?? "") + "حط رابط (يوتيوب أو أي موقع) وبيفتح بنافذة عائمة فوق كل شي."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "https://www.youtube.com/watch?v=…"
        if let s = NSPasteboard.general.string(forType: .string), s.hasPrefix("http") { field.stringValue = s }
        a.accessoryView = field
        a.addButton(withTitle: "عوّم")
        a.addButton(withTitle: "إلغاء")
        a.window.initialFirstResponder = field
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var s = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty && !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), url.host != nil else { NSSound.beep(); return }
        open(Browser.playerURL(for: url, time: nil))
    }
}

/// Reads the active tab of Safari and Chromium browsers through AppleScript.
enum Browser {
    private static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "org.chromium.Chromium",
        "com.operasoftware.Opera",
    ]
    private static let safari: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]

    static func isSupported(_ id: String) -> Bool { chromium.contains(id) || safari.contains(id) }

    struct Grab { let url: URL; let title: String?; let time: Int?; let paused: Bool }

    /// Pauses the first playing video and returns its time in seconds (-1 when there is none).
    private static let js = "(function(){var v=document.querySelector('video');if(!v)return -1;var t=Math.floor(v.currentTime);v.pause();return t;})()"

    static func grab(bundleID id: String) -> Grab? {
        let isSafari = safari.contains(id)
        let tab = isSafari ? "current tab of front window" : "active tab of front window"
        guard let urlString = run("tell application id \"\(id)\" to return URL of \(tab)"),
              let url = URL(string: urlString) else { return nil }
        let title = run("tell application id \"\(id)\" to return \(isSafari ? "name" : "title") of \(tab)")
        let jsCall = isSafari
            ? "tell application id \"\(id)\" to do JavaScript \"\(js)\" in \(tab)"
            : "tell application id \"\(id)\" to execute \(tab) javascript \"\(js)\""
        let t = run(jsCall).flatMap { Double($0) }.map { Int($0) }
        return Grab(url: url, title: title, time: t.flatMap { $0 >= 0 ? $0 : nil }, paused: t != nil)
    }

    private static func run(_ source: String) -> String? {
        var err: NSDictionary?
        let r = NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err { onLog("applescript error: \(err[NSAppleScript.errorMessage] ?? err)") }
        return err == nil ? r?.stringValue : nil
    }

    /// YouTube links open as a clean watch URL (the player script then shows only the video).
    static func playerURL(for url: URL, time: Int?) -> URL {
        let host = url.host?.lowercased() ?? ""
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var id: String?
        var start = time
        if host.hasSuffix("youtu.be") {
            id = url.pathComponents.dropFirst().first
        } else if host.hasSuffix("youtube.com") {
            let parts = url.pathComponents
            if url.path == "/watch" { id = comps?.queryItems?.first { $0.name == "v" }?.value }
            else if parts.count >= 3, ["shorts", "live", "embed"].contains(parts[1]) { id = parts[2] }
        }
        if start == nil, let t = comps?.queryItems?.first(where: { $0.name == "t" })?.value {
            start = Int(t.trimmingCharacters(in: CharacterSet(charactersIn: "s")))
        }
        guard let id, !id.isEmpty else { return url }
        var s = "https://www.youtube.com/watch?v=\(id)"
        if let start, start > 0 { s += "&t=\(start)s" }
        return URL(string: s) ?? url
    }

    /// Shown once: without this browser setting OnOn can't pause the original tab or keep the time.
    static func tipAboutJavaScript(appName: String) {
        let key = "jsTipShown"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let a = NSAlert()
        a.messageText = "الفيديو الأصلي لسا شغّال"
        a.informativeText = "مشان OnOn يوقّف الفيديو بالمتصفح ويكمّل من نفس الثانية، فعّل بـ \(appName):\nView ← Developer ← Allow JavaScript from Apple Events\n(بسفاري: Develop ← Allow JavaScript from Apple Events)"
        NSApp.activate()
        a.runModal()
    }
}
