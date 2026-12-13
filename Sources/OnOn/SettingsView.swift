import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SettingsTab: Hashable { case general, apps, permissions }

final class SettingsUI: ObservableObject {
    @Published var tab: SettingsTab = .general
}

enum SettingsWindow {
    static let ui = SettingsUI()
    private static var window: NSWindow?

    static func show(tab: SettingsTab? = nil) {
        if let tab { ui.tab = tab }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "OnOn"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(ui: ui))
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var ui: SettingsUI

    var body: some View {
        TabView(selection: $ui.tab) {
            GeneralTab().tabItem { Label("عام", systemImage: "gearshape") }.tag(SettingsTab.general)
            AppsTab().tabItem { Label("التطبيقات", systemImage: "square.stack.3d.up") }.tag(SettingsTab.apps)
            PermissionsTab().tabItem { Label("الأذونات", systemImage: "lock.shield") }.tag(SettingsTab.permissions)
        }
        .padding(12)
        .frame(width: 600, height: 500)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

// MARK: General

struct GeneralTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section("الاختصارات") {
                LabeledContent("ثبّت / فك تثبيت النافذة الحالية") { ShortcutRecorder(shortcut: $prefs.toggleKey) }
                LabeledContent("وضع الشبح لكل المثبّتات") { ShortcutRecorder(shortcut: $prefs.ghostKey) }
                LabeledContent("خبّي / رجّع كل المثبّتات") { ShortcutRecorder(shortcut: $prefs.hideKey) }
                LabeledContent("فك تثبيت الكل") { ShortcutRecorder(shortcut: $prefs.unpinAllKey) }
                LabeledContent("عوّم الفيديو من المتصفح") { ShortcutRecorder(shortcut: $prefs.videoKey) }
            }
            Section("السلوك") {
                Picker("نعومة الحركة", selection: $prefs.fps) {
                    Text("15 إطار (أوفر للبطارية)").tag(15)
                    Text("30 إطار").tag(30)
                    Text("60 إطار (الأنعم)").tag(60)
                }
                Toggle("النوافذ المثبّتة بتلحقك على كل المساحات (Spaces)", isOn: $prefs.followSpaces)
                Toggle("وميض أزرق على حواف النافذة المثبّتة", isOn: $prefs.glow)
                LabeledContent("شفافية وضع الشبح") {
                    Slider(value: $prefs.ghostOpacity, in: 0.15...0.9).frame(width: 180)
                }
                Toggle("افتح OnOn مع تشغيل الماك", isOn: Binding(get: { prefs.openAtLogin }, set: { prefs.openAtLogin = $0 }))
            }
            Section("الفيديو") {
                Text("المتصفحات بتوقّف رسم الفيديو لما تتغطّى نافذتها، فالنسخة العائمة بتصير سودا. للفيديو استعمل «عوّم الفيديو»: بياخد الفيديو من التاب الحالي (سفاري، كروم، آرك، إيدج، بريف) وبيكمّلو بمشغّل عائم حقيقي فوق كل شي.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("حركات على النافذة المثبّتة") {
                Text("• كليك: بتجيب النافذة الأصلية لقدّام.\n• سحب: بتحرّك النافذة بدون ما تفتحها.\n• سكرول: بيسكرول جوّاتها بدون ما تفتحها.\n• ⌥ + سكرول: بتغيّر الشفافية.\n• كليك يمين أو ⌥ + كليك: قائمة OnOn.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Apps

struct AppsTab: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("أعطِ أي تطبيق اختصار خاص فيه: بتكبسه، بيتثبّت فوق (وإذا التطبيق مسكّر بيفتحه وبيثبّته). وبتقدر تخليه يتثبّت تلقائياً، أو توقّف كل المثبّتات لما يكون قدّامك (متل الألعاب).")
                .font(.callout).foregroundStyle(.secondary)
            List {
                ForEach($prefs.rules) { $rule in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: rule.path))
                            .resizable().frame(width: 26, height: 26)
                        Text(rule.name).lineLimit(1)
                        Spacer()
                        ShortcutRecorder(shortcut: $rule.hotkey)
                        Toggle("تلقائي", isOn: $rule.autoPin).toggleStyle(.checkbox)
                            .help("ثبّت نافذته تلقائياً أول ما تطلع")
                        Toggle("وقّف", isOn: $rule.pauseWhenActive).toggleStyle(.checkbox)
                            .help("خبّي كل المثبّتات لما يكون هالتطبيق قدّام")
                        Button { prefs.rules.removeAll { $0.bundleID == rule.bundleID } } label: {
                            Image(systemName: "trash")
                        }.buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }
            }
            .overlay {
                if prefs.rules.isEmpty {
                    Text("ما في تطبيقات لسا").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("أضف تطبيق…", action: pickApp)
                Menu("أضف من الشغّالين") {
                    ForEach(runningApps(), id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "") { if let u = app.bundleURL { prefs.addApp(at: u) } }
                    }
                }
                .fixedSize()
            }
        }
    }

    private func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != Windows.ownPID && $0.bundleIdentifier != nil }
            .filter { a in !prefs.rules.contains { $0.bundleID == a.bundleIdentifier } }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func pickApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowsMultipleSelection = true
        if p.runModal() == .OK { p.urls.forEach(prefs.addApp) }
    }
}

// MARK: Permissions

struct PermissionsTab: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Form {
                Section {
                    row(ok: Permissions.screen, title: "تسجيل الشاشة",
                        why: "مشان OnOn يعرض نسخة حيّة من النافذة فوق كل شي. ما في شي بيتسجّل ولا بينحفظ.",
                        ask: Permissions.requestScreen, open: Permissions.openScreenSettings)
                    row(ok: Permissions.accessibility, title: "تسهيلات الاستخدام",
                        why: "مشان يجيب النافذة الأصلية لقدّام، يحرّكها، ويعرف أي نافذة مفتوحة.",
                        ask: Permissions.requestAccessibility, open: Permissions.openAccessibilitySettings)
                } footer: {
                    Text("بعد ما تعطي صلاحية تسجيل الشاشة، ممكن يطلب منك الماك تسكّر OnOn وتفتحه من جديد.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }

    private func row(ok: Bool, title: String, why: String, ask: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange).font(.title2)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).bold()
                Text(why).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !ok {
                    HStack {
                        Button("اطلب الإذن") { ask() }
                        Button("افتح الإعدادات") { open() }
                    }
                } else {
                    Text("تمام ✓").font(.caption).foregroundStyle(.green)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: Shortcut recorder

/// Holds a recorder's listening state (a class, because the recorder's key monitor outlives a view update).
final class RecorderModel: ObservableObject {
    @Published var recording = false
    private var monitor: Any?

    func start(onRecord: @escaping (Shortcut) -> Void) {
        HotkeyCenter.shared.recording = true
        HotkeyCenter.shared.removeAll()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.stop(); return nil }   // Esc cancels
            let s = Shortcut(event: e)
            if s.modifiers == 0 && !Shortcut.fKeys.contains(s.keyCode) { NSSound.beep(); return nil }
            onRecord(s)
            self?.stop()
            return nil
        }
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
        HotkeyCenter.shared.recording = false
        PinManager.shared.reloadHotkeys()
    }
}

struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    @StateObject private var model = RecorderModel()

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                Text(model.recording ? "اكبس الاختصار…" : (shortcut?.display ?? "سجّل اختصار"))
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(minWidth: 96)
            }
            if shortcut != nil && !model.recording {
                Button { shortcut = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func toggle() {
        if model.recording { model.stop(); return }
        let binding = $shortcut
        model.start { binding.wrappedValue = $0 }
    }
}
