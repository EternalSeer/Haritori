import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct KeyBinding: Equatable {
    var code: Int
    var modifiers: Int  // Carbon: cmdKey, shiftKey, optionKey, controlKey
    var label: String
}

/// What a global hotkey can do.
enum HotAction: String, CaseIterable {
    case capture, quickCapture, pinClipboard, togglePins, ocr, ocrCopy

    var title: String {
        switch self {
        case .capture: return L("Capture", "截图", "撮影")
        case .quickCapture: return L("Quick capture (save the whole screen to a file)", "快速截图（整屏直接存文件）", "クイック撮影（画面全体をファイルに保存）")
        case .pinClipboard: return L("Pin the clipboard", "贴出剪贴板内容", "クリップボードをピン留め")
        case .togglePins: return L("Hide / show all pins", "隐藏 / 显示全部贴图", "すべてのピンを隠す / 表示")
        case .ocr: return L("Capture and recognize text", "截图并识别文字", "撮影して文字を認識")
        case .ocrCopy: return L("Capture and copy text", "截图并复制文字", "撮影して文字をコピー")
        }
    }

    var defaultBinding: KeyBinding {
        switch self {
        case .capture: return KeyBinding(code: kVK_F1, modifiers: 0, label: "F1")
        case .quickCapture: return KeyBinding(code: kVK_F1, modifiers: shiftKey, label: "⇧F1")
        case .pinClipboard: return KeyBinding(code: kVK_F3, modifiers: 0, label: "F3")
        case .togglePins: return KeyBinding(code: kVK_F3, modifiers: shiftKey, label: "⇧F3")
        case .ocr: return KeyBinding(code: kVK_F4, modifiers: 0, label: "F4")
        case .ocrCopy: return KeyBinding(code: kVK_F4, modifiers: shiftKey, label: "⇧F4")
        }
    }

    func perform() {
        switch self {
        case .capture: CaptureSession.start()
        case .quickCapture: CaptureSession.quick()
        case .pinClipboard: Pins.addFromClipboard()
        case .togglePins: Pins.toggleAll()
        case .ocr: CaptureSession.start(auto: .ocr)
        case .ocrCopy: CaptureSession.start(auto: .ocrCopy)
        }
    }

    /// (Re)register every hotkey; returns the ones another app already holds.
    @discardableResult
    static func registerAll() -> [HotAction] {
        HotKeys.unregisterAll()
        return allCases.filter { action in
            let b = Settings.binding(for: action)
            return !HotKeys.register(key: b.code, modifiers: b.modifiers) { action.perform() }
        }
    }
}

enum Settings {
    private static let defaults = UserDefaults.standard

    /// Interface language: "en", "zh" or "ja"; until one is picked, the system's first language.
    static var language: String {
        get { defaults.string(forKey: "language") ?? String((Locale.preferredLanguages.first ?? "en").prefix(2)) }
        set { defaults.set(newValue, forKey: "language") }
    }

    /// Where quick captures go.
    static var saveDirectory: URL {
        get {
            defaults.string(forKey: "saveDirectory").map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        }
        set { defaults.set(newValue.path, forKey: "saveDirectory") }
    }

    /// Give the hotkeys back while a full-screen app (a game) is in front. On unless turned off.
    static var yieldToFullScreen: Bool {
        get { defaults.object(forKey: "yieldToFullScreen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "yieldToFullScreen") }
    }

    static func binding(for action: HotAction) -> KeyBinding {
        // Stored as "code,modifiers,label".
        guard let parts = defaults.string(forKey: "hotkey." + action.rawValue)?.split(separator: ",", maxSplits: 2),
              parts.count == 3, let code = Int(parts[0]), let modifiers = Int(parts[1]) else { return action.defaultBinding }
        return KeyBinding(code: code, modifiers: modifiers, label: String(parts[2]))
    }

    static func setBinding(_ b: KeyBinding, for action: HotAction) {
        defaults.set("\(b.code),\(b.modifiers),\(b.label)", forKey: "hotkey." + action.rawValue)
    }
}

/// While another app fills a whole screen (a game, a full-screen video), the global hotkeys are released
/// so the keys reach that app; they come back when it leaves the front or leaves full screen.
enum FullScreenGuard {
    private(set) static var suspended = false
    private static var timer: Timer?
    private static var awake: NSObjectProtocol?

    static func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                          queue: .main) { _ in check() }
        // An app can go full screen without becoming active again, so also look every second and a half.
        // Without this, App Nap delays the timer for a long time while Haritori sits in the background.
        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "watching for full-screen apps")
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in check() }
        check()
    }

    /// True when one of `windows` covers one of `screens` completely (both in the same coordinates).
    static func fillsAScreen(_ windows: [CGRect], screens: [CGRect]) -> Bool {
        windows.contains { w in screens.contains { w.contains($0) } }
    }

    static func check() {
        guard !Preferences.shared.recording else { return }
        var fullScreen = false
        if Settings.yieldToFullScreen, let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
            let windows = list.compactMap { info -> CGRect? in
                // Any layer: a focused full-screen game (SDL, as Dota 2) raises its window far above the normal layer 0.
                guard info[kCGWindowOwnerPID] as? Int32 == front.processIdentifier,
                      let dict = info[kCGWindowBounds] as? NSDictionary else { return nil }
                return CGRect(dictionaryRepresentation: dict)
            }
            let screens = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
                .map { CGDisplayBounds($0) }
            fullScreen = fillsAScreen(windows, screens: screens)
        }
        guard fullScreen != suspended else { return }
        NSLog("Haritori: hotkeys %@ (front app: %@)", fullScreen ? "released" : "restored",
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?")
        suspended = fullScreen
        if suspended { HotKeys.unregisterAll() } else { HotAction.registerAll() }
    }

    static func selfTest() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        assert(fillsAScreen([CGRect(x: 0, y: 0, width: 2560, height: 1440)], screens: [screen]))
        // A maximized window stops under the menu bar: not full screen.
        assert(!fillsAScreen([CGRect(x: 0, y: 25, width: 2560, height: 1415)], screens: [screen]))
        // Full screen on the second display counts too.
        assert(fillsAScreen([CGRect(x: 2560, y: 0, width: 1920, height: 1080)], screens: [screen, CGRect(x: 2560, y: 0, width: 1920, height: 1080)]))
    }
}

/// The interface text in the chosen language.
func L(_ en: String, _ zh: String, _ ja: String) -> String { ["zh": zh, "ja": ja][Settings.language] ?? en }

final class Preferences: NSObject {
    static let shared = Preferences()
    private var window: NSWindow?
    private var monitor: Any?
    /// Waiting for a key press for a new hotkey: the hotkeys are off on purpose.
    var recording: Bool { monitor != nil }
    private let pathLabel = NSTextField(labelWithString: "")

    private static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]

    func show() {
        if window == nil {
            var rows: [[NSView]] = HotAction.allCases.enumerated().map { index, action in
                let button = NSButton(title: Settings.binding(for: action).label, target: self, action: #selector(record))
                button.tag = index
                button.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
                return [NSTextField(labelWithString: action.title), button]
            }
            pathLabel.stringValue = Settings.saveDirectory.path
            pathLabel.lineBreakMode = .byTruncatingMiddle
            pathLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true
            let choose = NSButton(title: L("Choose…", "选择…", "選択…"), target: self, action: #selector(chooseFolder))
            rows.append([NSTextField(labelWithString: L("Save to", "保存位置", "保存先")), NSStackView(views: [pathLabel, choose])])
            let login = NSButton(checkboxWithTitle: L("Launch Haritori at login", "登录时启动 Haritori", "ログイン時に Haritori を起動"), target: self, action: #selector(toggleLogin))
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            rows.append([NSGridCell.emptyContentView, login])
            let yield = NSButton(checkboxWithTitle: L("Turn shortcuts off while a full-screen app (a game) is in front", "全屏程序（如游戏）在前台时，快捷键不生效", "フルスクリーンのアプリ（ゲームなど）が前面にある間はショートカットを無効にする"), target: self, action: #selector(toggleYield))
            yield.state = Settings.yieldToFullScreen ? .on : .off
            rows.append([NSGridCell.emptyContentView, yield])

            let language = NSPopUpButton(title: "", target: self, action: #selector(languagePicked))
            language.addItems(withTitles: ["English", "中文", "日本語"])
            language.selectItem(at: ["en", "zh", "ja"].firstIndex(of: Settings.language) ?? 0)
            rows.append([NSTextField(labelWithString: "Language"), language])

            let grid = NSGridView(views: rows)
            grid.column(at: 0).xPlacement = .trailing
            grid.rowSpacing = 10
            grid.translatesAutoresizingMaskIntoConstraints = false
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = L("Haritori Preferences", "Haritori 偏好设置", "Haritori 設定")
            w.isReleasedWhenClosed = false
            let content = NSView()
            content.addSubview(grid)
            NSLayoutConstraint.activate([
                grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
                grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
                grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
                grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24)])
            w.contentView = content
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Wait for the next key press and make it the action's hotkey. Esc keeps the old one.
    @objc private func record(_ sender: NSButton) {
        guard monitor == nil else { return }
        let action = HotAction.allCases[sender.tag]
        let old = Settings.binding(for: action)
        sender.title = L("Press the new shortcut… (Esc cancels)", "按下新快捷键…（Esc 取消）", "新しいショートカットを押してください…（Esc でキャンセル）")
        HotKeys.unregisterAll()  // or pressing the current hotkey would fire it instead of being recorded
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            let code = Int(event.keyCode), flags = event.modifierFlags
            let modifiers = (flags.contains(.command) ? cmdKey : 0) | (flags.contains(.shift) ? shiftKey : 0)
                | (flags.contains(.option) ? optionKey : 0) | (flags.contains(.control) ? controlKey : 0)
            if code != kVK_Escape {
                // A plain letter as a global hotkey would swallow typing everywhere.
                guard Self.functionKeys[code] != nil || modifiers & (cmdKey | optionKey | controlKey) != 0 else {
                    NSSound.beep()
                    return nil
                }
                let name = Self.functionKeys[code] ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
                let symbols = (modifiers & controlKey != 0 ? "⌃" : "") + (modifiers & optionKey != 0 ? "⌥" : "")
                    + (modifiers & shiftKey != 0 ? "⇧" : "") + (modifiers & cmdKey != 0 ? "⌘" : "")
                Settings.setBinding(KeyBinding(code: code, modifiers: modifiers, label: symbols + name), for: action)
            }
            NSEvent.removeMonitor(monitor!)
            monitor = nil
            if HotAction.registerAll().contains(action) {
                Settings.setBinding(old, for: action)
                HotAction.registerAll()
                let alert = NSAlert()
                alert.messageText = L("This shortcut is already taken", "这个快捷键已被占用", "このショートカットはすでに使われています")
                alert.informativeText = L("Another app or another Haritori feature uses it. The previous one, \(old.label), is back.", "它已被其他程序或 Haritori 的另一个功能使用，已恢复为原来的 \(old.label)。", "ほかのアプリまたは Haritori の別の機能が使っています。元の \(old.label) に戻しました。")
                alert.runModal()
            }
            sender.title = Settings.binding(for: action).label
            if FullScreenGuard.suspended { HotKeys.unregisterAll() }
            return nil
        }
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = Settings.saveDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Settings.saveDirectory = url
        pathLabel.stringValue = url.path
    }

    @objc private func languagePicked(_ sender: NSPopUpButton) {
        Settings.language = ["en", "zh", "ja"][sender.indexOfSelectedItem]
        (NSApp.delegate as? AppDelegate)?.buildMenu()
        // Rebuild this window in the new language.
        window?.close()
        window = nil
        show()
    }

    @objc private func toggleYield(_ sender: NSButton) {
        Settings.yieldToFullScreen = sender.state == .on
        FullScreenGuard.check()
    }

    @objc private func toggleLogin(_ sender: NSButton) {
        do {
            if sender.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            sender.state = sender.state == .on ? .off : .on
            NSAlert(error: error).runModal()
        }
    }
}
