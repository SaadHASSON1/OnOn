import AppKit
import ScreenCaptureKit

enum OnOnError: LocalizedError {
    case windowNotFound
    var errorDescription: String? { "ما لقيت النافذة. يمكن تكون انسكّرت." }
}

/// A pinned window: a live ScreenCaptureKit mirror of another app's window, shown in a floating panel
/// exactly over the real window whenever the real one gets covered.
final class PinnedWindow: NSObject, SCStreamOutput, SCStreamDelegate {
    let windowID: CGWindowID
    let pid: pid_t
    let appName: String
    let bundleID: String?
    var title: String
    private(set) var frame: CGRect      // global CG coordinates (top-left origin)
    private(set) var ax: AXUIElement?
    let panel = OverlayPanel()
    let glow = GlowPanel()

    var opacity: CGFloat = 1 { didSet { applyLook() } }
    var ghost = false { didSet { applyLook(); PinManager.shared.changed() } }
    var autoPinned = false
    /// When the window last moved or resized; the glow hides until it has been still for a moment.
    var lastMove = Date.distantPast
    var onClosed: ((PinnedWindow) -> Void)?
    private(set) var mirrorShown = false

    private var stream: SCStream?
    private let config = SCStreamConfiguration()
    private let queue = DispatchQueue(label: "onon.capture", qos: .userInteractive)
    private var scale: CGFloat = 2
    private var fast = false
    private var closed = false

    init(info: WinInfo) {
        windowID = info.id
        pid = info.pid
        let app = NSRunningApplication(processIdentifier: info.pid)
        appName = app?.localizedName ?? info.owner
        bundleID = app?.bundleIdentifier
        title = info.title
        frame = info.bounds
        super.init()
        ax = AX.window(pid: pid, id: windowID)
        panel.mirror.owner = self
        panel.setFrame(Windows.cocoaRect(frame), display: false)
        glow.follow(Windows.cocoaRect(frame))
        applyLook()
    }

    var displayName: String {
        let t = title.isEmpty ? appName : "\(appName) — \(title)"
        return t.count > 48 ? String(t.prefix(47)) + "…" : t
    }

    // MARK: Capture

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let scw = content.windows.first(where: { $0.windowID == windowID }) else { throw OnOnError.windowNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: scw)
        scale = CGFloat(filter.pointPixelScale)
        config.width = max(2, Int(frame.width * scale))
        config.height = max(2, Int(frame.height * scale))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true
        config.includeChildWindows = true
        config.scalesToFit = true
        config.preservesAspectRatio = true
        config.queueDepth = 5
        config.minimumFrameInterval = frameInterval()
        let s = SCStream(filter: filter, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }

    func stop() {
        closed = true
        panel.orderOut(nil)
        glow.orderOut(nil)
        let s = stream
        stream = nil
        Task { try? await s?.stopCapture() }
    }

    /// Full frame rate only while the mirror is on screen; a trickle otherwise so the last frame stays fresh.
    private func frameInterval() -> CMTime {
        CMTime(value: 1, timescale: CMTimeScale(fast ? Prefs.shared.fps : 4))
    }

    func refreshFrameRate() {
        config.minimumFrameInterval = frameInterval()
        stream?.updateConfiguration(config) { _ in }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sb.isValid,
              let atts = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = atts.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pb = sb.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { [weak self] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self?.panel.mirror.imageLayer.contents = surface
            CATransaction.commit()
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.closed else { return }
            self.onClosed?(self)
        }
    }

    // MARK: Mirror visibility & geometry

    func setMirror(_ show: Bool) {
        guard show != mirrorShown else { return }
        mirrorShown = show
        if show {
            panel.orderFrontRegardless()
            panel.invalidateShadow()
        } else {
            panel.orderOut(nil)
        }
        fast = show
        refreshFrameRate()
    }

    func updateFrame(_ r: CGRect) {
        guard r != frame else { return }
        lastMove = Date()
        let resized = abs(r.width - frame.width) > 0.5 || abs(r.height - frame.height) > 0.5
        frame = r
        panel.setFrame(Windows.cocoaRect(r), display: true)
        glow.follow(Windows.cocoaRect(r))
        if resized {
            config.width = max(2, Int(r.width * scale))
            config.height = max(2, Int(r.height * scale))
            stream?.updateConfiguration(config) { _ in }
            panel.invalidateShadow()
        }
    }

    /// Shows the glow while the pinned window (real or mirror) is on screen, if the setting is on.
    func setGlow(_ on: Bool) {
        let still = Date().timeIntervalSince(lastMove) > 0.35
        glow.set(visible: on && still && Prefs.shared.glow && !ghost)
    }

    func applyLook() {
        panel.alphaValue = ghost ? min(opacity, CGFloat(Prefs.shared.ghostOpacity)) : opacity
        panel.ignoresMouseEvents = ghost
    }

    // MARK: Interaction (called by MirrorView)

    /// Clicking the mirror behaves like clicking an inactive window: it comes to the front.
    func activateReal() {
        if ax == nil { ax = AX.window(pid: pid, id: windowID) }
        setMirror(false)
        AX.bringToFront(pid: pid, window: ax)
        PinManager.shared.refreshSoon()
    }

    /// Drag the mirror to move the real window without focusing it.
    func move(toCGOrigin p: CGPoint) {
        if ax == nil { ax = AX.window(pid: pid, id: windowID) }
        lastMove = Date()
        glow.set(visible: false)
        frame.origin = p
        panel.setFrameOrigin(Windows.cocoaRect(frame).origin)
        glow.follow(Windows.cocoaRect(frame))
        if let ax { AX.move(ax, to: p) }
    }

    func handleScroll(_ e: NSEvent) {
        if e.modifierFlags.contains(.option) {
            let d = (e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 300 : e.scrollingDeltaY / 20)
            opacity = min(1, max(0.15, opacity + d))
            return
        }
        // Scroll the real window without bringing it to the front.
        guard let cg = e.cgEvent?.copy() else { return }
        if let f = CGEventField(rawValue: 91) { cg.setIntegerValueField(f, value: Int64(windowID)) }
        if let f = CGEventField(rawValue: 92) { cg.setIntegerValueField(f, value: Int64(windowID)) }
        cg.postToPid(pid)
    }

    func makeMenu() -> NSMenu {
        let m = NSMenu()
        let header = NSMenuItem(title: displayName, action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)
        m.addItem(ActionItem("اعرض النافذة الأصلية") { [weak self] in self?.activateReal() })
        let g = ActionItem("وضع الشبح (الكليك بيمرق من خلالها)") { [weak self] in self?.ghost.toggle() }
        g.state = ghost ? .on : .off
        m.addItem(g)
        let opItem = NSMenuItem(title: "الشفافية", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in [100, 85, 70, 50, 30] {
            let it = ActionItem("\(v)%") { [weak self] in self?.opacity = CGFloat(v) / 100 }
            it.state = abs(opacity * 100 - CGFloat(v)) < 3 ? .on : .off
            sub.addItem(it)
        }
        opItem.submenu = sub
        m.addItem(opItem)
        m.addItem(.separator())
        m.addItem(ActionItem("فك التثبيت") { [weak self] in
            guard let self else { return }
            PinManager.shared.unpin(self)
        })
        return m
    }
}

/// Borderless floating panel that never takes focus and follows you across Spaces and over full-screen apps.
final class OverlayPanel: NSPanel {
    let mirror = MirrorView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        animationBehavior = .none
        contentView = mirror
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class MirrorView: NSView {
    weak var owner: PinnedWindow?
    let imageLayer = CALayer()
    private var downMouse: NSPoint?
    private var startOrigin: CGPoint = .zero
    private var dragged = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resize
        imageLayer.frame = bounds
        layer?.addSublayer(imageLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.option) || e.modifierFlags.contains(.control) { showMenu(e); return }
        downMouse = NSEvent.mouseLocation
        startOrigin = owner?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with e: NSEvent) {
        guard let start = downMouse, let owner else { return }
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if !dragged && hypot(dx, dy) < 4 { return }
        dragged = true
        owner.move(toCGOrigin: CGPoint(x: startOrigin.x + dx, y: startOrigin.y - dy))
    }

    override func mouseUp(with e: NSEvent) {
        defer { downMouse = nil }
        guard downMouse != nil, !dragged else { return }
        owner?.activateReal()
    }

    override func rightMouseDown(with e: NSEvent) { showMenu(e) }

    override func scrollWheel(with e: NSEvent) { owner?.handleScroll(e) }

    private func showMenu(_ e: NSEvent) {
        guard let owner else { return }
        NSMenu.popUpContextMenu(owner.makeMenu(), with: e, for: self)
    }
}

/// NSMenuItem that runs a closure.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}
