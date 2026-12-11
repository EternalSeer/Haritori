import AppKit
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "scissors", accessibilityDescription: "Haritori")
        buildMenu()
        // Never shown (no Dock icon), but it is what makes ⌘X ⌘C ⌘V ⌘A work in the text fields.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        NSApp.mainMenu = NSMenu()
        NSApp.mainMenu?.addItem(editItem)

        let taken = HotAction.registerAll().map { Settings.binding(for: $0).label }
        if !taken.isEmpty {
            let alert = NSAlert()
            alert.messageText = L("Shortcuts already taken: \(taken.joined(separator: ", "))", "快捷键被占用：\(taken.joined(separator: "、"))", "使用中のショートカット：\(taken.joined(separator: "、"))")
            alert.informativeText = L("Another app has registered these shortcuts. The features are still available from the menu bar icon.", "这些快捷键已被其他程序注册，仍可以从菜单栏图标使用对应功能。", "これらのショートカットはほかのアプリが登録しています。機能はメニューバーのアイコンから引き続き使えます。")
            alert.runModal()
        }
        FullScreenGuard.start()
        // Ask for the Screen Recording permission at first launch rather than at the first F1.
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    }

    /// The status menu; built again when the language changes.
    func buildMenu() {
        let menu = NSMenu()
        for (index, action) in HotAction.allCases.enumerated() {
            let item = menu.addItem(withTitle: action.title, action: #selector(run), keyEquivalent: "")
            item.target = self
            item.tag = index
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Preferences…", "偏好设置…", "設定…"), action: #selector(preferences), keyEquivalent: ",").target = self
        menu.addItem(withTitle: L("Quit Haritori", "退出 Haritori", "Haritori を終了"), action: #selector(NSApplication.terminate), keyEquivalent: "q")
        statusItem.menu = menu
    }

    @objc private func run(_ sender: NSMenuItem) { HotAction.allCases[sender.tag].perform() }
    @objc private func preferences() { Preferences.shared.show() }
}

if CommandLine.arguments.contains("--selftest") {
    OverlayView.selfTest()
    OCR.selfTest()
    Stitcher.selfTest()
    FullScreenGuard.selfTest()
    Geometry.selfTest()
    exit(0)
}

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--uitest"), CommandLine.arguments.count > i + 1 {
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async { UITest.run(into: CommandLine.arguments[i + 1]) }
    app.run()
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
