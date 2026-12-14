import AppKit

func makeMainMenu() -> NSMenu {
    let menu = NSMenu()
    // AppKit reserves the first submenu for the application, not editing commands.
    let application = NSMenuItem()
    application.submenu = NSMenu(title: "Howrly-Remaster")
    menu.addItem(application)
    let edit = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
    let submenu = NSMenu(title: "Edit")
    for (title, action, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"),
                               ("Copy", "copy:", "c"), ("Paste", "paste:", "v"),
                               ("Select All", "selectAll:", "a")] {
        let item = submenu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        item.keyEquivalentModifierMask = .command
    }
    submenu.addItem(.separator())
    let emoji = submenu.addItem(withTitle: "Emoji & Symbols", action: #selector(NSApplication.orderFrontCharacterPalette(_:)), keyEquivalent: " ")
    emoji.keyEquivalentModifierMask = [.control, .command]
    emoji.target = NSApp
    edit.submenu = submenu
    menu.addItem(edit)
    return menu
}
