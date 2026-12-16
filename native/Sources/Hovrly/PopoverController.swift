import AppKit
import Combine

private final class ClockListView: NSStackView {
    override var isFlipped: Bool { true }
}

// MARK: - Popover root

final class PopoverController: NSViewController, NSTextFieldDelegate {
    let store: ClockStore
    private let catalog: CityCatalog
    /// Fired when the content height changes (list grow/shrink) — host repositions the panel.
    var onContentResize: (() -> Void)?

    private let listStack = ClockListView()
    private let scrollView = NSScrollView()
    private var listHeight: NSLayoutConstraint!
    private let searchField = NSTextField(string: "")
    private let searchHint = NSTextField(labelWithString: "")
    private let resultsStack = NSStackView()
    private var matches: [City] = []
    private var selectedMatch = 0
    private var sliderView: TimeSliderView!
    private var settingsColumn: SettingsColumn!
    private var observation: AnyCancellable?
    var isEditingLabel: Bool {
        listStack.arrangedSubviews.contains { ($0 as? ClockRowView)?.isRenaming == true }
    }

    func finishEditing() {
        for case let row as ClockRowView in listStack.arrangedSubviews {
            row.finishEditing()
        }
        view.window?.endEditing(for: nil)
        view.window?.makeFirstResponder(view.window)
        searchField.stringValue = ""
        matches = []
        selectedMatch = 0
        showMatches()
    }

    init(store: ClockStore, catalog: CityCatalog = .shared) {
        self.store = store
        self.catalog = catalog
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func loadView() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 0
        root.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

        // Search
        let search = makeSearchRow()
        root.addArrangedSubview(search)
        resultsStack.orientation = .vertical
        resultsStack.spacing = 0
        resultsStack.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 6, right: 16)
        resultsStack.isHidden = true
        root.addArrangedSubview(resultsStack)

        root.addArrangedSubview(HairlineView())

        // Clock list
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 2
        listStack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        listStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = listStack
        listStack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor).isActive = true
        listHeight = scrollView.heightAnchor.constraint(equalToConstant: 12)
        listHeight.isActive = true
        root.addArrangedSubview(scrollView)

        root.addArrangedSubview(HairlineView())

        // Slider
        sliderView = TimeSliderView(store: store)
        sliderView.onScrub = { [weak self] in
            self?.refreshRowTimes()
        }
        root.addArrangedSubview(sliderView)

        root.addArrangedSubview(HairlineView())

        // Settings
        settingsColumn = SettingsColumn(store: store)
        root.addArrangedSubview(settingsColumn)

        root.widthAnchor.constraint(equalToConstant: 280).isActive = true
        for child in root.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }

        view = root
        view.wantsLayer = true

        rebuildClocks()
        refreshRowTimes()
        observation = store.changeSignal.receive(on: RunLoop.main).sink { [weak self] change in
            guard let self else { return }
            if change == .clocks { self.rebuildClocks() }
            self.sliderView.syncFormat()
            self.settingsColumn.refresh()
            self.refreshRowTimes()
            self.onContentResize?()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(
            self, selector: #selector(onTick),
            name: .hovrlyTick, object: nil
        )
    }

    // MARK: Search

    private func makeSearchRow() -> NSView {
        let icon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "search")!)
        icon.contentTintColor = .tertiaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false

        searchField.placeholderString = L10n.addCity
        searchField.delegate = self
        searchField.font = .systemFont(ofSize: 13)
        searchField.drawsBackground = false
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.translatesAutoresizingMaskIntoConstraints = false

        searchHint.font = .systemFont(ofSize: 11)
        searchHint.textColor = .secondaryLabelColor
        searchHint.alignment = .right
        searchHint.lineBreakMode = .byTruncatingHead
        searchHint.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        searchHint.translatesAutoresizingMaskIntoConstraints = false

        let row = NSView()
        row.addSubview(icon)
        row.addSubview(searchField)
        row.addSubview(searchHint)
        // Field stretches; the hint hugs its content on the right.
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchHint.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 34),
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 14),
            icon.heightAnchor.constraint(equalToConstant: 14),
            searchField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            searchField.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            searchField.trailingAnchor.constraint(equalTo: searchHint.leadingAnchor, constant: -8),
            searchHint.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            searchHint.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            // Placeholder must be visible even when empty: minimum field width.
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 130),
        ])
        return row
    }

    func controlTextDidChange(_ obj: Notification) {
        guard obj.object as? NSTextField === searchField else { return }
        matches = catalog.search(searchField.stringValue)
        selectedMatch = 0
        showMatches()
    }

    private func showMatches() {
        resultsStack.arrangedSubviews.forEach { resultsStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        resultsStack.isHidden = matches.isEmpty
        searchHint.stringValue = matches.isEmpty && !searchField.stringValue.isEmpty ? L10n.notFound : ""
        for (index, city) in matches.enumerated() {
            let button = NSButton(title: city.searchTitle, target: self, action: #selector(selectMatch(_:)))
            button.tag = index
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize: 12)
            button.lineBreakMode = .byTruncatingTail
            button.contentTintColor = index == selectedMatch ? .controlAccentColor : .labelColor
            button.toolTip = "\(city.fullName) · \(city.timezone)"
            resultsStack.addArrangedSubview(button)
            button.widthAnchor.constraint(equalTo: resultsStack.widthAnchor, constant: -32).isActive = true
            button.heightAnchor.constraint(equalToConstant: 25).isActive = true
        }
        onContentResize?()
    }

    @objc private func selectMatch(_ sender: NSButton) {
        selectedMatch = sender.tag
        addMatch()
    }

    // Add city on Enter only — not on focus loss (clicking eye/elsewhere used to add accidentally).
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            searchField.stringValue = ""
            searchHint.stringValue = ""
            matches = []
            showMatches()
            view.window?.makeFirstResponder(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            addMatch()
            return true
        }
        if commandSelector == #selector(NSResponder.moveDown(_:)) || commandSelector == #selector(NSResponder.moveUp(_:)) {
            guard !matches.isEmpty else { return true }
            selectedMatch = (selectedMatch + (commandSelector == #selector(NSResponder.moveDown(_:)) ? 1 : matches.count - 1)) % matches.count
            showMatches()
            return true
        }
        return false
    }

    private func addMatch() {
        guard matches.indices.contains(selectedMatch) else { return }
        let city = matches[selectedMatch]
        let entry = Clock(city: city)
        if !store.clocks.contains(where: { $0.timezone == entry.timezone && $0.full == entry.full }) {
            store.clocks.append(entry)
        }
        searchField.stringValue = ""
        searchHint.stringValue = ""
        matches = []
        showMatches()
    }

    // MARK: Clock list

    private func rebuildClocks() {
        let existing = listStack.arrangedSubviews.compactMap { $0 as? ClockRowView }
        for row in existing where !store.clocks.contains(where: { $0.id == row.clockID }) {
            listStack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        for clock in store.clocks {
            if existing.contains(where: { $0.clockID == clock.id }) { continue }
            let row = ClockRowView(store: store, clock: clock)
            listStack.addArrangedSubview(row)
            row.listStack = listStack
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -20).isActive = true
        }
        for (index, clock) in store.clocks.enumerated() {
            if let row = listStack.arrangedSubviews.first(where: { ($0 as? ClockRowView)?.clockID == clock.id }),
               listStack.arrangedSubviews[index] !== row {
                listStack.removeArrangedSubview(row)
                listStack.insertArrangedSubview(row, at: index)
            }
        }
        // Host (panel) tracks content size changes.
        fit(maxHeight: .greatestFiniteMagnitude)
        onContentResize?()
    }

    func fit(maxHeight: CGFloat) {
        let contentHeight = CGFloat(store.clocks.count * 34 + 10)
        let chromeHeight = view.fittingSize.height - listHeight.constant
        listHeight.constant = min(contentHeight, max(32, maxHeight - chromeHeight))
    }

    // MARK: Refresh

    @objc private func onTick() {
        sliderView.syncLive()
        refreshRowTimes()
    }

    private func refreshRowTimes() {
        let date = sliderView.currentDate
        for case let row as ClockRowView in listStack.arrangedSubviews {
            row.refresh(date: date)
        }
    }

}

// MARK: - Hairline separator

final class HairlineView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.16).setFill()
        dirtyRect.fill()
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Time badge (sun/moon pill)

final class TimeBadgeView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var badgeWidth: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        // Must be false: manual constraints from ClockRowView would otherwise
        // fight the auto-generated zero-size frame constraints → invisible badge.
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 11

        icon.contentTintColor = .black
        icon.translatesAutoresizingMaskIntoConstraints = false

        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.alignment = .center
        label.textColor = .black
        label.translatesAutoresizingMaskIntoConstraints = false

        let content = NSStackView(views: [icon, label])
        content.spacing = 4
        content.alignment = .centerY
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        badgeWidth = widthAnchor.constraint(equalToConstant: 70)
        NSLayoutConstraint.activate([
            badgeWidth,
            heightAnchor.constraint(equalToConstant: 22),
            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
            content.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            icon.widthAnchor.constraint(equalToConstant: 12),
            icon.heightAnchor.constraint(equalToConstant: 12),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh(time: String, morning: Bool) {
        badgeWidth.constant = time.hasSuffix("AM") || time.hasSuffix("PM") ? 78 : 70
        label.stringValue = time
        let symbol = morning ? "sun.max.fill" : "moon.fill"
        let cfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        if morning {
            layer?.backgroundColor = NSColor(red: 0.976, green: 0.757, blue: 0.200, alpha: 1).cgColor // #F9C133
            label.textColor = .black
            icon.contentTintColor = NSColor(red: 0.55, green: 0.40, blue: 0.02, alpha: 1) // dark amber
        } else {
            layer?.backgroundColor = NSColor(red: 0.169, green: 0.180, blue: 0.459, alpha: 1).cgColor // #2B2E75
            label.textColor = .white
            icon.contentTintColor = NSColor(red: 0.78, green: 0.82, blue: 1.0, alpha: 1) // pale blue
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let text = NSMutableAttributedString(string: time, attributes: [
            .paragraphStyle: paragraph,
            .font: NSFont.monospacedDigitSystemFont(ofSize: time.hasSuffix("AM") || time.hasSuffix("PM") ? 11 : 12, weight: .medium),
            .foregroundColor: morning ? NSColor.black : NSColor.white
        ])
        for suffix in [" AM", " PM"] where time.hasSuffix(suffix) {
            text.addAttribute(.font, value: NSFont.systemFont(ofSize: 7, weight: .medium),
                              range: NSRange(location: (time as NSString).length - 3, length: 3))
        }
        label.attributedStringValue = text
    }
}

// MARK: - Hover highlight (stadium: semicircle ends + straight middle)

/// Stadium hover highlight via explicit arc path: two semicircles + straight
/// top/bottom edges. No reliance on layer.cornerRadius.
final class CapsuleView: NSView {
    private let shape = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        shape.fillColor = NSColor.clear.cgColor
        shape.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull(), "fillColor": NSNull()]
        layer?.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let r = h / 2
        let midY = h / 2

        let p = CGMutablePath()
        // Left semicircle: top → bottom, counterclockwise.
        p.addArc(center: CGPoint(x: r, y: midY), radius: r,
                 startAngle: .pi / 2, endAngle: .pi * 1.5, clockwise: false)
        // Right semicircle: bottom → top, counterclockwise.
        // addArc auto-connects with a straight line (bottom edge).
        p.addArc(center: CGPoint(x: w - r, y: midY), radius: r,
                 startAngle: .pi * 1.5, endAngle: .pi / 2, clockwise: false)
        p.closeSubpath() // top edge

        shape.path = p
        shape.frame = bounds
    }

    func setFill(_ color: NSColor) {
        shape.fillColor = color.cgColor
    }
}

private final class ClockNameField: NSTextField {
    var onRename: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isEditable else { return super.hitTest(point) }
        return frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if !isEditable, event.clickCount == 2 { onRename?() }
        else if isEditable { super.mouseDown(with: event) }
    }
}

final class ClockRowView: NSView, NSTextFieldDelegate {
    var isRenaming: Bool { nameField.isEditable }
    private let store: ClockStore
    let clockID: String
    private var clock: Clock

    private let badge = TimeBadgeView()
    private let nameField = ClockNameField(string: "")
    private let eyeButton = NSButton()
    private let delButton = NSButton()
    private var tracking: NSTrackingArea?
    private var hoverHighlight: CapsuleView!

    init(store: ClockStore, clock: Clock) {
        self.store = store
        self.clockID = clock.id
        self.clock = clock
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        // Hover highlight layer behind content.
        hoverHighlight = CapsuleView()
        hoverHighlight.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hoverHighlight)

        nameField.stringValue = clock.full
        nameField.font = .systemFont(ofSize: 13)
        nameField.lineBreakMode = .byTruncatingTail
        nameField.isEditable = false
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.focusRingType = .none
        nameField.delegate = self
        nameField.translatesAutoresizingMaskIntoConstraints = false

        nameField.onRename = { [weak self] in self?.beginRename() }
        nameField.toolTip = L10n.ru ? "Двойной клик — изменить подпись" : "Double-click to rename"
        let menu = NSMenu()
        let rename = NSMenuItem(title: L10n.ru ? "Изменить подпись…" : "Rename…", action: #selector(beginRename), keyEquivalent: "")
        rename.target = self
        menu.addItem(rename)
        nameField.menu = menu

        configureButton(eyeButton, symbol: clock.tray ? "eye" : "eye.slash", action: #selector(toggleTray))
        configureButton(delButton, symbol: "xmark", action: #selector(removeClock))
        delButton.isHidden = true
        delButton.alphaValue = 0

        // Constraint layout (no inner NSStackView): eye pinned to the right edge,
        // delete appears to its left on hover, badge natural width, name truncates.
        for v in [badge, nameField, eyeButton, delButton] {
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            hoverHighlight.leadingAnchor.constraint(equalTo: leadingAnchor),
            hoverHighlight.trailingAnchor.constraint(equalTo: trailingAnchor),
            hoverHighlight.topAnchor.constraint(equalTo: topAnchor),
            hoverHighlight.bottomAnchor.constraint(equalTo: bottomAnchor),

            badge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),

            nameField.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 6),
            nameField.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameField.trailingAnchor.constraint(equalTo: delButton.leadingAnchor, constant: -6),

            delButton.trailingAnchor.constraint(equalTo: eyeButton.leadingAnchor, constant: -4),
            delButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            delButton.widthAnchor.constraint(equalToConstant: 20),
            delButton.heightAnchor.constraint(equalToConstant: 20),

            eyeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            eyeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            eyeButton.widthAnchor.constraint(equalToConstant: 20),
            eyeButton.heightAnchor.constraint(equalToConstant: 20),

            heightAnchor.constraint(equalToConstant: 32),
        ])

        // Drag to reorder (restores the original's sortable list).
        let drag = NSPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        addGestureRecognizer(drag)

        refresh(date: Date())
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Injected by the popover after adding to the list stack; used for drag reorder.
    weak var listStack: NSStackView?
    private var dragStartIndex = -1
    private var dragCurrentIndex = -1

    @objc private func dragged(_ g: NSPanGestureRecognizer) {
        guard let list = listStack else { return }
        let translation = g.translation(in: list).y
        switch g.state {
        case .began:
            dragStartIndex = list.arrangedSubviews.firstIndex(of: self) ?? -1
            dragCurrentIndex = dragStartIndex
        case .changed:
            guard dragStartIndex >= 0 else { return }
            let rowHeight: CGFloat = 34 // 32 + 2 spacing
            let target = max(0, min(list.arrangedSubviews.count - 1,
                                    dragStartIndex + Int((translation / rowHeight).rounded())))
            if target != dragCurrentIndex {
                list.removeArrangedSubview(self)
                list.insertArrangedSubview(self, at: target)
                dragCurrentIndex = target
                hoverHighlight.setFill(NSColor.labelColor.withAlphaComponent(0.10))
            }
        case .ended, .cancelled:
            hoverHighlight.setFill(.clear)
            // Persist the new order.
            let order = list.arrangedSubviews.compactMap { ($0 as? ClockRowView)?.clockID }
            store.clocks.sort { a, b in
                (order.firstIndex(of: a.id) ?? Int.max) < (order.firstIndex(of: b.id) ?? Int.max)
            }
            dragStartIndex = -1
        default:
            break
        }
    }

    private func configureButton(_ button: NSButton, symbol: String, action: Selector) {
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        button.contentTintColor = .secondaryLabelColor
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self, userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        delButton.isHidden = false
        delButton.alphaValue = 1
        hoverHighlight.setFill(NSColor.labelColor.withAlphaComponent(0.18))
    }

    override func mouseExited(with event: NSEvent) {
        delButton.alphaValue = 0
        delButton.isHidden = true
        hoverHighlight.setFill(.clear)
    }

    func refresh(date: Date) {
        guard let updated = store.clocks.first(where: { $0.id == clockID }) else { return }
        clock = updated
        let morning = clock.isDay(at: date)
        badge.refresh(
            time: TZTime.time(in: clock.timezone, at: date, twentyFourHour: store.twentyFourHour),
            morning: morning
        )
        if !nameField.isEditable { nameField.stringValue = clock.full }
        eyeButton.image = NSImage(systemSymbolName: clock.tray ? "eye" : "eye.slash", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        eyeButton.contentTintColor = clock.tray ? .controlAccentColor : .secondaryLabelColor
    }

    // MARK: Actions

    @objc private func toggleTray() {
        store.toggle(clockID)
    }

    @objc private func removeClock() {
        store.clocks.removeAll { $0.id == clockID }
    }

    // MARK: Inline rename

    func finishEditing() { endRename(commit: true) }

    @objc private func beginRename() {
        guard !nameField.isEditable else { return }
        NSApp.activate(ignoringOtherApps: true)
        nameField.isEditable = true
        nameField.isBordered = true
        nameField.drawsBackground = true
        nameField.backgroundColor = .textBackgroundColor
        nameField.focusRingType = .none
        nameField.stringValue = clock.full
        window?.makeFirstResponder(nameField)
    }

    private func endRename(commit: Bool) {
        guard nameField.isEditable else { return }
        let trimmed = (nameField.currentEditor()?.string ?? nameField.stringValue).trimmingCharacters(in: .whitespaces)
        nameField.isEditable = false
        nameField.abortEditing()
        if commit { store.rename(clockID, to: trimmed) }
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.backgroundColor = nil
        nameField.stringValue = store.clocks.first(where: { $0.id == clockID })?.full ?? clock.full
        window?.makeFirstResponder(window)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard obj.object as? NSTextField === nameField else { return }
        // An auxiliary input window may take key status without becoming the
        // frontmost application. Keep the field editable for its text insertion.
        guard window?.isKeyWindow == true else { return }
        endRename(commit: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control === nameField else { return false }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            nameField.stringValue = clock.full
            endRename(commit: false)
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            endRename(commit: true)
            return true
        }
        return false
    }
}

// MARK: - Time slider (custom-drawn, like the original's 1px thumb)

final class TimeSliderView: NSView {
    var onScrub: (() -> Void)?

    private let store: ClockStore
    private let nowLabel = NSTextField(labelWithString: "")
    private let startLabel = NSTextField(labelWithString: "")
    private let endLabel = NSTextField(labelWithString: "")
    private var labelLeading: NSLayoutConstraint!
    private var dragMinutes: Double?
    private var lastLiveMinute = -1
    private let formatter = DateFormatter()

    init(store: ClockStore) {
        self.store = store
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        nowLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        nowLabel.textColor = .labelColor
        nowLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nowLabel)
        for label in [startLabel, endLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 9, weight: .regular)
            label.textColor = .labelColor.withAlphaComponent(0.70)
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7).isActive = true
        }
        startLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16).isActive = true
        endLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16).isActive = true
        labelLeading = nowLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 58),
            nowLabel.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            labelLeading,
        ])

        syncLive(force: true)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Minutes from midnight represented by the slider (drag position or live time).
    private var minutes: Double {
        dragMinutes ?? liveMinutes()
    }

    var currentDate: Date {
        dragMinutes.map { TZTime.preview(minutes: $0) } ?? .now
    }

    private func liveMinutes() -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double(c.hour! * 60 + c.minute!)
    }

    // MARK: Drawing

    var trackRect: NSRect { NSRect(x: 16, y: 30, width: max(0, bounds.width - 32), height: 3) }
    var thumbRect: NSRect {
        NSRect(x: trackRect.minX + trackRect.width * CGFloat(minutes / 1440) - 1,
               y: trackRect.midY - 9, width: 2, height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Layout (flipped, top→bottom): now-label row (~18pt), gap, track (3pt), gap, edge labels.
        let path = NSBezierPath(roundedRect: trackRect, xRadius: 1.5, yRadius: 1.5)
        NSColor.labelColor.withAlphaComponent(0.15).setFill()
        path.fill()

        // Thumb: 2px accent line.
        NSColor.controlAccentColor.setFill()
        NSBezierPath(rect: thumbRect).fill()

    }

    private func updateNowLabel() {
        let df = formatter
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = store.twentyFourHour ? "HH:mm" : "h:mm a"
        nowLabel.stringValue = df.string(from: currentDate)
        df.dateFormat = store.twentyFourHour ? "HH:mm" : "h a"
        startLabel.stringValue = df.string(from: Calendar.current.startOfDay(for: .now))
        endLabel.stringValue = df.string(from: TZTime.preview(minutes: 1439))

        let trackWidth = bounds.width - 32
        let x = 16 + trackWidth * CGFloat(minutes / 1440)
        let half = nowLabel.fittingSize.width / 2
        let clampedX = min(max(x, 16 + half), bounds.width - 16 - half)
        labelLeading.constant = clampedX - half
    }

    override func layout() {
        updateNowLabel()
        super.layout()
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        scrub(to: event)
    }

    override func mouseDragged(with event: NSEvent) {
        scrub(to: event)
    }

    override func mouseUp(with event: NSEvent) {
        // Snap back to live time on release.
        dragMinutes = nil
        updateNowLabel()
        needsDisplay = true
        onScrub?()
    }

    private func scrub(to event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let trackWidth = bounds.width - 32
        let frac = min(max((p.x - 16) / trackWidth, 0), 1)
        let m = min(1439, Double(frac) * 1440)
        dragMinutes = abs(m - liveMinutes()) < 1 ? nil : m
        updateNowLabel()
        needsDisplay = true
        onScrub?()
    }

    // MARK: Sync

    func syncLive(force: Bool = false) {
        let m = liveMinutes()
        if Int(m) != lastLiveMinute || force {
            lastLiveMinute = Int(m)
            if dragMinutes == nil {
                updateNowLabel()
                needsDisplay = true
            }
        }
    }

    func syncFormat() {
        needsDisplay = true
        updateNowLabel()
    }
}

// MARK: - Settings (menu-like rows with checkmarks)

final class SettingsColumn: NSView {
    private let store: ClockStore
    private var rows: [(key: ReferenceWritableKeyPath<ClockStore, Bool>, view: SettingRowView)] = []

    private static let items: [(key: ReferenceWritableKeyPath<ClockStore, Bool>, title: String)] = [
        (\ClockStore.twentyFourHour, L10n.h24),
        (\ClockStore.compact, L10n.compact),
        (\ClockStore.autoStart, L10n.autoStart),
    ]

    init(store: ClockStore) {
        self.store = store
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // Order: 24h, compact city names, date format, launch at login, quit.
        for (key, title) in Self.items {
            if key == \ClockStore.autoStart {
                let date = DateFormatRowView(store: store)
                stack.addArrangedSubview(date)
                date.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
            }
            let row = SettingRowView(title: title, on: store[keyPath: key]) { [weak self] in
                store[keyPath: key].toggle()
                self?.refresh()
                if let error = store.error {
                    let alert = NSAlert()
                    alert.messageText = title
                    alert.informativeText = error
                    alert.runModal()
                }
            }
            rows.append((key, row))
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
        }

        // Quit row, separated like a menu item.
        let quit = QuitRowView()
        stack.addArrangedSubview(quit)
        quit.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        for r in rows {
            r.view.setOn(store[keyPath: r.key])
        }
    }
}

// MARK: - Date format row: label on its own line, full-width segmented control below

final class DateFormatRowView: NSView {
    init(store: ClockStore) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: L10n.dateFormat)
        label.textColor = .tertiaryLabelColor
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false

        let seg = NSSegmentedControl()
        seg.segmentStyle = .rounded
        seg.segmentDistribution = .fillEqually
        seg.segmentCount = DateFormat.allCases.count
        for f in DateFormat.allCases {
            seg.setLabel(L10n.segmentName(f), forSegment: f.rawValue)
        }
        seg.selectedSegment = store.dateFormat.rawValue
        seg.font = .systemFont(ofSize: 10)
        seg.controlSize = .small
        seg.translatesAutoresizingMaskIntoConstraints = false

        let target = PopupTarget(store: store, seg: seg)
        seg.target = target
        seg.action = #selector(PopupTarget.changed)
        self.target = target

        addSubview(label)
        addSubview(seg)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            seg.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 7),
            seg.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            seg.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            seg.heightAnchor.constraint(equalToConstant: 22),
            seg.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    private var target: PopupTarget?
}

private final class PopupTarget: NSObject {
    let store: ClockStore
    let seg: NSSegmentedControl

    init(store: ClockStore, seg: NSSegmentedControl) {
        self.store = store
        self.seg = seg
    }

    @objc func changed() {
        if let f = DateFormat(rawValue: seg.selectedSegment) {
            store.dateFormat = f
        }
    }
}

final class SettingRowView: NSView {
    private let check = NSImageView()
    private let title = NSTextField(labelWithString: "")

    init(title: String, on: Bool, action: @escaping () -> Void) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let click = NSClickGestureRecognizer(target: self, action: #selector(clicked))
        addGestureRecognizer(click)
        self.action = action

        check.contentTintColor = .labelColor
        check.translatesAutoresizingMaskIntoConstraints = false

        self.title.stringValue = title
        self.title.font = .systemFont(ofSize: 13)
        self.title.translatesAutoresizingMaskIntoConstraints = false

        addSubview(check)
        addSubview(self.title)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            check.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            check.centerYAnchor.constraint(equalTo: centerYAnchor),
            check.widthAnchor.constraint(equalToConstant: 13),
            check.heightAnchor.constraint(equalToConstant: 13),
            self.title.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: 9),
            self.title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            self.title.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setOn(on)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var action: () -> Void = {}

    func setOn(_ on: Bool) {
        check.image = on
            ? NSImage(systemSymbolName: "checkmark", accessibilityDescription: "on")?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreas.isEmpty {
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self, userInfo: nil
            ))
        }
    }

    override func mouseEntered(with event: NSEvent) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func clicked() {
        action()
    }
}

// MARK: - Quit row

final class QuitRowView: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: L10n.quit)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        let icon = NSImageView(image: NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)!)
        icon.contentTintColor = .labelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 13),
            icon.heightAnchor.constraint(equalToConstant: 13),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 28),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(clicked))
        addGestureRecognizer(click)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingAreas.isEmpty {
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self, userInfo: nil
            ))
        }
    }

    override func mouseEntered(with event: NSEvent) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @objc private func clicked() {
        NSApp.terminate(nil)
    }
}
