import AppKit

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // no Dock icon, as the original
        let menu = NSMenu()
        let edit = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            submenu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        submenu.addItem(.separator())
        let emoji = submenu.addItem(withTitle: "Emoji & Symbols", action: #selector(NSApplication.orderFrontCharacterPalette(_:)), keyEquivalent: " ")
        emoji.keyEquivalentModifierMask = [.control, .command]
        emoji.target = NSApp
        edit.submenu = submenu
        menu.addItem(edit)
        NSApp.mainMenu = menu
        let store = ClockStore.shared
        statusBarController = StatusBarController(store: store)

        #if DEBUG
        // Debug helper: HOVRLY_SHOW_POPOVER=1 .build/debug/Hovrly
        if ProcessInfo.processInfo.environment["HOVRLY_SHOW_POPOVER"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.statusBarController?.togglePopover()
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBarController?.invalidate()
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
