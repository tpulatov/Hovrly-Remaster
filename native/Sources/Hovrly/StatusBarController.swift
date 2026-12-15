import Foundation
import AppKit
import Combine

/// Borderless panel that can accept keyboard input (for the search field).
private final class PopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PanelBackgroundView: NSVisualEffectView {
    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        // Mask the visual-effect backdrop itself, not only its content layer.
        if maskImage?.size != bounds.size {
            maskImage = NSImage(size: bounds.size, flipped: false) { rect in
                NSColor.white.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
                return true
            }
        }
    }
}

/// Owns the menu-bar status item: title building, a minute tick, and the popover panel.
///
/// The popover is a borderless NSPanel positioned manually under the status item,
/// not an NSPopover: NSPopover anchors only at presentation time and does not
/// reliably re-anchor when the status item's title width changes.
final class StatusBarController: NSObject {
    let store: ClockStore

    private let item: NSStatusItem
    private var panel: NSPanel?
    private var popoverVC: PopoverController?
    private var tick: Timer?
    private var outsideClickMonitor: Any?
    private var escMonitor: Any?
    private var appSwitchObserver: Any?
    private var frameObserver: Any?
    private var moveObserver: Any?

    init(store: ClockStore) {
        self.store = store

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        super.init()

        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.postsFrameChangedNotifications = true

        store.changeSignal
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildTitle() }
            .store(in: &cancellables)

        rebuildTitle()
        startTicking()
    }

    private var cancellables = Set<AnyCancellable>()

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            togglePopover()
        }
    }

    // MARK: - Popover panel

    func togglePopover() {
        if panel?.isVisible == true {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        if popoverVC == nil {
            popoverVC = PopoverController(store: store)
            popoverVC?.onContentResize = { [weak self] in
                self?.reposition()
            }
        }

        if panel == nil {
            // Vibrant background like NSPopover, rounded corners, no arrow.
            let vc = popoverVC!
            let effect = PanelBackgroundView()
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = 10
            effect.layer?.masksToBounds = true

            effect.addSubview(vc.view)
            vc.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                vc.view.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                vc.view.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                vc.view.topAnchor.constraint(equalTo: effect.topAnchor),
                vc.view.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])

            let p = PopoverPanel(
                contentRect: .zero,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .popUpMenu
            p.hasShadow = true
            p.isOpaque = false
            p.backgroundColor = .clear
            p.contentView = effect
            panel = p
        }

        reposition()
        panel?.orderFrontRegardless()
        panel?.makeKey()

        // Reposition AFTER AppKit actually resizes/moves the status item button.
        // rebuildTitle alone is too early: the frame is still the old one at that point.
        frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: item.button, queue: .main
        ) { [weak self] _ in
            self?.reposition()
        }
        if let w = item.button?.window {
            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification,
                object: w, queue: .main
            ) { [weak self] _ in
                self?.reposition()
            }
        }

        // Close on click outside (but not on the status item itself — that toggles).
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return }
            if self.popoverVC?.isEditingLabel == true { return }
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.CharacterPaletteIM" { return }
            // A global event has no reliable local window. Ignore our status button's
            // screen rectangle so its mouse-up action performs the toggle exactly once.
            if let button = self.item.button, let window = button.window,
               window.convertToScreen(button.convert(button.bounds, to: nil)).contains(NSEvent.mouseLocation) { return }
            self.closePopover()
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, event.window === self?.panel,
               !(self?.panel?.firstResponder is NSTextView) {
                self?.closePopover()
                return nil
            }
            return event
        }
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] notification in
            if self?.popoverVC?.isEditingLabel == true { return }
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
               app.bundleIdentifier != "com.apple.CharacterPaletteIM" {
                self?.closePopover()
            }
        }
    }

    private func closePopover() {
        popoverVC?.finishEditing()
        panel?.orderOut(nil)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        if let m = escMonitor { NSEvent.removeMonitor(m); escMonitor = nil }
        if let o = appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(o); appSwitchObserver = nil }
        if let o = frameObserver { NotificationCenter.default.removeObserver(o); frameObserver = nil }
        if let o = moveObserver { NotificationCenter.default.removeObserver(o); moveObserver = nil }
    }

    /// Recompute panel size (content height varies with the clock list) and position
    /// (status item slides as its title width changes). Called on every title/content change.
    private func reposition() {
        guard let panel, let button = item.button, let buttonWindow = button.window else { return }
        guard let vc = popoverVC else { return }

        let screen = buttonWindow.screen ?? NSScreen.main!
        let btnRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        vc.fit(maxHeight: btnRect.minY - screen.visibleFrame.minY - 12)
        vc.view.layoutSubtreeIfNeeded()
        let size = vc.view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        panel.setContentSize(size)

        var x = btnRect.midX - size.width / 2
        x = max(screen.visibleFrame.minX + 6, min(x, screen.visibleFrame.maxX - size.width - 6))
        let y = btnRect.minY - size.height - 6
        panel.setFrameOrigin(NSPoint(x: x, y: y))

        #if DEBUG
        if ProcessInfo.processInfo.environment["HOVRLY_DEBUG_POS"] == "1" {
            NSLog("reposition: buttonFrame=\(button.frame) btnRect=\(btnRect) size=\(size) -> x=\(x) y=\(y) screen=\(screen.frame)")
        }
        #endif
    }

    // MARK: - Right-click menu

    private func showMenu() {
        closePopover()
        let menu = NSMenu()
        let about = NSMenuItem(title: L10n.about, action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L10n.quit, action: #selector(quit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        item.button?.performClick(self)
        item.menu = nil
    }

    @objc private func openAbout() {
        NSWorkspace.shared.open(URL(string: "https://github.com/tpulatov/Howrly-Remaster")!)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Title

    func rebuildTitle() {
        var clockTitles: [String] = []
        for clock in store.clocks where clock.tray {
            let label = store.compact ? compactName(clock.name) : clock.name
            let time = TZTime.time(in: clock.timezone, twentyFourHour: store.twentyFourHour)
            clockTitles.append("\(label) \(time)")
        }

        var title = clockTitles.joined(separator: "   ")
        let datePart = TZTime.dateString(format: store.dateFormat)
        if !datePart.isEmpty {
            title = (!clockTitles.isEmpty ? "" : " ") + datePart + "  " + title
        }

        item.button?.title = title
        item.button?.image = title.trimmingCharacters(in: .whitespaces).isEmpty
            ? NSImage(systemSymbolName: "clock", accessibilityDescription: L10n.about) : nil

        // Do NOT reposition here: AppKit resizes the status item asynchronously.
        // The NSView.frameDidChangeNotification observer (set in showPopover) fires
        // after the resize and repositions the panel at the correct coordinates.
    }

    /// Mirrors the original `parseClockName`: emoji stays as-is; 1–2 spaces → initials; else first 3 letters.
    func compactName(_ name: String) -> String {
        let isEmoji = name.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmoji }
        if isEmoji { return name }

        let spaces = name.split(separator: " ", omittingEmptySubsequences: false).count - 1
        if spaces == 1 || spaces == 2 {
            let words = name.split(whereSeparator: \.isWhitespace)
            let initials = words.compactMap { $0.first }.map(String.init).joined()
            return initials.uppercased()
        }
        return String(name.prefix(3)).uppercased()
    }

    // MARK: - Tick

    private var lastMinute = -1

    private func startTicking() {
        tick = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let now = Date()
            let minute = Calendar.current.component(.minute, from: now)
            if minute != self.lastMinute {
                self.lastMinute = minute
                self.rebuildTitle()
                NotificationCenter.default.post(name: .hovrlyTick, object: now)
            }
        }
    }

    func invalidate() {
        tick?.invalidate()
    }
}

extension Notification.Name {
    static let hovrlyTick = Notification.Name("HovrlyTick")
}
