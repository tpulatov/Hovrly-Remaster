import AppKit
import Combine

func expect(_ condition: @autoclosure () throws -> Bool, _ message: String = #function) throws {
    guard try condition() else { throw NSError(domain: message, code: 1) }
}

func descendants<T: NSView>(_ view: NSView, of type: T.Type) -> [T] {
    (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants($0, of: type) }
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hovrly-tests-\(UUID())")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let legacy = dir.appendingPathComponent("legacy.json")
let original = Data(#"{"clocks":[{"name":"Berlin","full":"Berlin, DE","timezone":"Europe/Berlin","tray":1}],"date":"on"}"#.utf8)
try original.write(to: legacy)
let destination = dir.appendingPathComponent("native")
let store = ClockStore(directory: destination, legacyURL: legacy)
try expect(store.error == nil, "import")
let id = store.clocks[0].id
store.rename(id, to: "Home")
store.toggle(id)
let restored = ClockStore(directory: destination, legacyURL: legacy)
try expect(restored.clocks[0].id == id && restored.clocks[0].name == "Home", "identity persists")
try expect(!restored.clocks[0].tray && restored.dateFormat == .compact, "preferences persist")
try expect(try Data(contentsOf: legacy) == original, "Electron file unchanged")
try expect(try Data(contentsOf: destination.appendingPathComponent("import-backup.json")) == original, "backup")
print("PASS import, backup, persistent identity, isolated settings")

var signals = 0
let observation = store.changeSignal.sink { _ in signals += 1 }
store.clocks = (0..<2).map { _ in Clock(name: "Home", full: "Home", timezone: "UTC", tray: false) }
let first = store.clocks[0].id
store.toggle(first)
store.rename(first, to: "Office")
try expect(store.clocks[0].tray && !store.clocks[1].tray, "independent toggles")
try expect(store.clocks[0].id == first && store.clocks[1].full == "Home", "independent rename")
store.clocks.removeAll { $0.id == first }
try expect(store.clocks.count == 1 && signals == 4, "one signal per mutation")
print("PASS duplicate names and change signals")

let corrupt = dir.appendingPathComponent("corrupt")
try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
let broken = Data("broken json".utf8)
let url = corrupt.appendingPathComponent("settings.json")
try broken.write(to: url)
let invalid = ClockStore(directory: corrupt)
invalid.compact.toggle()
try expect(invalid.error != nil && (try Data(contentsOf: url)) == broken, "corrupt file preserved")
print("PASS unreadable settings protected")

for invalidJSON in [
    #"{"clocks":[{"id":"same","name":"A","full":"A","timezone":"UTC","tray":true},{"id":"same","name":"B","full":"B","timezone":"UTC","tray":false}]}"#,
    #"{"clocks":[{"name":"A","full":"A","timezone":"Invalid/Zone","tray":true}]}"#
] {
    let data = Data(invalidJSON.utf8)
    try data.write(to: url)
    let invalid = ClockStore(directory: corrupt)
    try expect(invalid.error != nil && (try Data(contentsOf: url)) == data, "invalid clock data protected")
}
print("PASS duplicate IDs and invalid timezones rejected without overwriting")

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/New_York")!
for (month, day) in [(3, 8), (11, 1)] {
    let date = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    for minutes in [0, 90, 720, 1439] {
        let preview = TZTime.preview(minutes: Double(minutes), on: date, calendar: calendar)
        try expect(calendar.component(.hour, from: preview) == minutes / 60, "DST hour")
        try expect(calendar.component(.minute, from: preview) == minutes % 60, "DST minute")
        try expect(calendar.isDate(preview, inSameDayAs: date), "same day")
    }
    let gap = TZTime.preview(minutes: 150, on: date, calendar: calendar)
    try expect(calendar.component(.hour, from: gap) == (month == 3 ? 3 : 2), "missing hour advances")
}
let noon = calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
try expect(TZTime.time(in: "America/New_York", at: noon, twentyFourHour: true) == "12:00", "24h")
try expect(!TZTime.time(in: "America/New_York", at: noon, twentyFourHour: false).isEmpty, "12h")
try expect(TZTime.dateString(format: .timeOnly).isEmpty, "hidden date")
print("PASS DST, midnight, 12/24-hour time")

_ = NSApplication.shared
let controller = PopoverController(store: store)
let root = controller.view
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = root // Never order this test window on screen.
func settle() {
    RunLoop.main.run(until: Date().addingTimeInterval(0.03))
    window.setContentSize(root.fittingSize)
    root.layoutSubtreeIfNeeded()
}
settle()
let row = descendants(root, of: ClockRowView.self)[0]
for use24 in [true, false] {
    store.twentyFourHour = use24
    settle()
    try expect(descendants(root, of: ClockRowView.self)[0] === row, "row reused")
    let capsule = descendants(row, of: CapsuleView.self)[0]
    let badge = descendants(row, of: TimeBadgeView.self)[0]
    try expect(row.bounds.contains(capsule.frame), "highlight inside row")
    try expect(abs(badge.frame.minX - 6) < 0.1, "badge inset")
    try expect(abs(capsule.bounds.height - 32) < 0.1, "stadium height")
    for time in ["5:25 AM", "12:25 AM", "1:25 PM", "12:59 PM", "00:00", "23:59"] {
        for day in [true, false] {
            badge.refresh(time: time, morning: day)
            root.layoutSubtreeIfNeeded()
            let expectedWidth: CGFloat = time.hasSuffix("AM") || time.hasSuffix("PM") ? 78 : 70
            try expect(abs(badge.frame.width - expectedWidth) < 0.1, "fixed badge width: \(time)")
            let text = descendants(badge, of: NSTextField.self)[0]
            try expect(text.fittingSize.width <= text.frame.width + 0.1, "badge text fits: \(time)")
            let icon = descendants(badge, of: NSImageView.self)[0]
            let area = text.alignmentRect(forFrame: text.frame)
            let iconArea = icon.alignmentRect(forFrame: icon.frame)
            let group = badge.convert(iconArea.union(area), from: text.superview)
            try expect(abs(group.midX - badge.bounds.midX) <= 0.5, "icon and time group centered within pixel rounding")
            try expect(abs(area.minX - iconArea.maxX - 4) < 0.1, "compact icon-to-time gap")
            let paragraph = text.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
            try expect(paragraph?.alignment == .center, "attributed time preserves centered alignment")
        }
    }
}
let field = descendants(row, of: NSTextField.self).first { $0.delegate === row }!
field.isEditable = true
field.stringValue = "Unfinished edit"
store.toggle(store.clocks[0].id)
settle()
try expect(field.stringValue == "Unfinished edit", "edit survives refresh")
field.isEditable = false
store.clocks.removeAll()
settle()
try expect(descendants(root, of: ClockRowView.self).isEmpty, "deleted row detached")
print("PASS AppKit row reuse, edit preservation, deletion, stadium geometry")

store.clocks = (0..<40).map { Clock(name: "City \($0)", full: "City \($0)", timezone: "UTC", tray: false) }
settle()
controller.fit(maxHeight: 600)
settle()
try expect(root.fittingSize.height <= 600.1, "panel height bounded")
let scroll = descendants(root, of: NSScrollView.self)[0]
try expect(scroll.documentView!.fittingSize.height > scroll.contentSize.height, "long list scrolls")
let slider = descendants(root, of: TimeSliderView.self)[0]
try expect(abs(slider.currentDate.timeIntervalSinceNow) < 1, "live slider uses actual instant")
for format in DateFormat.allCases {
    store.dateFormat = format
    try expect(ClockStore(directory: destination).dateFormat == format, "date format persists")
}
print("PASS bounded long list, live slider, all five date formats")

let settings = descendants(root, of: SettingsColumn.self)[0]
let settingRows = descendants(settings, of: SettingRowView.self)
let dateRow = descendants(settings, of: DateFormatRowView.self)[0]
let dateTitle = descendants(dateRow, of: NSTextField.self)[0]
let quitRow = descendants(settings, of: QuitRowView.self)[0]
let quitTitle = descendants(quitRow, of: NSTextField.self)[0]
let titleX = root.convert(dateTitle.bounds, from: dateTitle).minX
for setting in settingRows {
    let title = descendants(setting, of: NSTextField.self)[0]
    try expect(abs(root.convert(title.bounds, from: title).minX - titleX) < 0.1, "settings title alignment")
}
try expect(abs(root.convert(quitTitle.bounds, from: quitTitle).minX - titleX) < 0.1, "quit alignment")
let segments = descendants(dateRow, of: NSSegmentedControl.self)[0]
// AppKit's control frame includes OS-dependent visual outsets. Constraints
// position its alignment rectangle, not the external drawing frame.
let segmentFrame = root.convert(segments.alignmentRect(forFrame: segments.frame), from: segments.superview)
try expect(abs(segmentFrame.minX - 16) < 0.1 && abs(root.bounds.maxX - segmentFrame.maxX - 16) < 0.1,
           "symmetric date control insets: alignment=\(segmentFrame), root=\(root.bounds)")
try expect(segments.segmentDistribution == .fillEqually, "equal date segments")
let currentLabel = descendants(slider, of: NSTextField.self)[0]
let labelRect = currentLabel.alignmentRect(forFrame: currentLabel.frame)
try expect(labelRect.minX >= 15.9 && labelRect.maxX <= slider.bounds.width - 15.9, "slider label stays inside track")
print("PASS settings grid, symmetric equal segments, slider label constraints")

try expect(abs(slider.trackRect.minY - slider.thumbRect.minY - (slider.thumbRect.maxY - slider.trackRect.maxY)) < 0.01, "symmetric slider thumb")
try expect(quitTitle.textColor == .labelColor, "Quit normal color")
try expect(dateTitle.textColor == .tertiaryLabelColor, "date heading tertiary color")
try expect(descendants(quitRow, of: NSImageView.self).first?.image != nil, "Quit icon")
print("PASS centered thumb, Quit icon and label colors")

let catalogURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Sources/Hovrly/Resources/Cities.json")
let catalog = CityCatalog(urls: [catalogURL])
try expect(catalog.cities.count >= 4100, "catalog loaded")
for (query, name) in [("Сиэтл", "Seattle"), ("Мюнхен", "Munich"), ("Москва", "Moscow"), ("Париж", "Paris"), ("Нью-Йорк", "New York City"), ("MUNICH", "Munich"), ("São Paulo", "Sao Paulo")] {
    try expect(catalog.search(query).first?.name == name, "city alias: \(query)")
}
try expect(catalog.search("London", limit: 20).count > 1, "multiple results")
try expect(catalog.search("London CA").first?.country == "CA", "country disambiguation")
try expect(catalog.search("  ").isEmpty && catalog.search("London", limit: 0).isEmpty, "empty query")
try expect(CityCatalog(urls: []).cities.isEmpty, "missing catalog safe")
try expect(Set(catalog.cities.map(\.id)).count == catalog.cities.count, "unique GeoNames IDs")
let searchController = PopoverController(store: store, catalog: catalog)
let searchRoot = searchController.view
let search = descendants(searchRoot, of: NSTextField.self).first { $0.delegate === searchController }!
search.stringValue = "London"
searchController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
let choices = descendants(searchRoot, of: NSButton.self).filter { $0.action == NSSelectorFromString("selectMatch:") }
try expect(choices.count > 1 && choices.count <= 8, "search choices rendered")
let before = store.clocks.count
let chosenTitle = catalog.search("London")[1].fullName
// Invoke app actions directly; no synthetic keyboard or mouse events.
_ = searchController.control(search, textView: NSTextView(), doCommandBy: #selector(NSResponder.moveDown(_:)))
_ = searchController.control(search, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
try expect(store.clocks.count == before + 1 && store.clocks.last?.full == chosenTitle, "selected result added")
try expect(search.stringValue.isEmpty, "search cleared after adding")
search.stringValue = "Сиэтл"
searchController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
let choice = descendants(searchRoot, of: NSButton.self).first { $0.action == NSSelectorFromString("selectMatch:") }!
_ = choice.target?.perform(choice.action!, with: choice)
try expect(store.clocks.last?.timezone == "America/Los_Angeles", "click adds selected city")
let count = store.clocks.count
search.stringValue = "Berlin"
searchController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
_ = searchController.control(search, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
try expect(search.stringValue.isEmpty && store.clocks.count == count, "escape cancels without adding")
print("PASS Russian/English aliases, diacritics, disambiguation, multiple results and selection")

let iso = ISO8601DateFormatter()
func instant(_ text: String) -> Date { iso.date(from: text)! }
for city in catalog.cities {
    try expect(city.latitude != nil && city.longitude != nil, "catalog coordinates complete")
    try expect((-90...90).contains(city.latitude!) && (-180...180).contains(city.longitude!), "coordinate range")
}
// Greenwich, June solstice: sunrise ~03:43 UTC, sunset ~20:21 UTC.
for (time, day) in [("03:35", false), ("03:50", true), ("20:14", true), ("20:29", false)] {
    try expect(Daylight.isDay(at: instant("2026-06-21T\(time):00Z"), latitude: 51.48, longitude: 0) == day, "Greenwich horizon \(time)")
}
for (latitude, summerDay) in [(69.65, true), (-77.85, false), (90.0, true), (-90.0, false)] {
    for hour in [0, 6, 12, 18] {
        let suffix = String(format: "T%02d:00:00Z", hour)
        try expect(Daylight.isDay(at: instant("2026-06-21" + suffix), latitude: latitude, longitude: 18.96) == summerDay, "polar June")
        try expect(Daylight.isDay(at: instant("2026-12-21" + suffix), latitude: latitude, longitude: 18.96) == !summerDay, "polar December")
    }
}
let seattle = catalog.search("Seattle")[0]
let solarClock = Clock(city: seattle)
try expect(solarClock.isDay(at: instant("2026-12-15T20:00:00Z")), "Seattle daylight")
try expect(!solarClock.isDay(at: instant("2026-12-15T02:00:00Z")), "Seattle winter evening, before 21h")
try expect(Daylight.isDay(at: .now, latitude: .nan, longitude: 0) == nil, "invalid coordinates")
let fallback = Clock(name: "Home", full: "🏡", timezone: "UTC", tray: true)
try expect(fallback.isDay(at: instant("2026-12-15T12:00:00Z")) && !fallback.isDay(at: instant("2026-12-15T23:00:00Z")), "legacy fallback")
try expect(catalog.location(for: fallback) == nil, "renamed location not guessed")
let ambiguous = Clock(name: "Cambridge", full: "Cambridge", timezone: "Europe/London", tray: false)
let fixtureURL = dir.appendingPathComponent("ambiguous.json")
try Data(#"[{"n":"Cambridge","c":"GB","t":"Europe/London","i":"1"},{"n":"Cambridge","c":"GB","t":"Europe/London","i":"2"}]"#.utf8).write(to: fixtureURL)
try expect(CityCatalog(urls: [fixtureURL]).location(for: ambiguous) == nil, "ambiguous location not guessed")
let migratedDir = dir.appendingPathComponent("solar-import")
let migrated = ClockStore(directory: migratedDir, legacyURL: legacy, catalog: catalog)
try expect(migrated.clocks[0].latitude != nil, "old city coordinates recovered")
migrated.rename(migrated.clocks[0].id, to: "🏡")
let persisted = ClockStore(directory: migratedDir, catalog: catalog)
try expect(persisted.clocks[0].latitude == migrated.clocks[0].latitude && persisted.clocks[0].full == "🏡", "coordinates survive rename and reload")
try expect(try Data(contentsOf: legacy) == original, "solar migration preserves Electron data")
print("PASS solar horizon, polar seasons, selected instant, coordinates and safe migration")

let renameStore = ClockStore(directory: dir.appendingPathComponent("rename-ui"), catalog: catalog)
renameStore.clocks = [Clock(city: seattle)]
let renameRow = ClockRowView(store: renameStore, clock: renameStore.clocks[0])
renameRow.frame = NSRect(x: 0, y: 0, width: 260, height: 32)
renameRow.layoutSubtreeIfNeeded()
let renameField = descendants(renameRow, of: NSTextField.self).first { $0.delegate === renameRow }!
try expect(renameField.frame.width > 50, "rename target has usable width")
let renameItem = renameField.menu!.items[0]
_ = renameItem.target?.perform(renameItem.action!, with: renameItem)
try expect(renameField.isEditable, "rename action opens editor")
renameField.stringValue = "🏡 Дом, любимый дом"
_ = renameRow.control(renameField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
try expect(renameStore.clocks[0].name == "🏡 Дом, любимый дом" && renameStore.clocks[0].full == "🏡 Дом, любимый дом", "arbitrary title preserved including comma")
try expect(renameStore.clocks[0].latitude == seattle.latitude, "rename keeps coordinates")
_ = renameItem.target?.perform(renameItem.action!, with: renameItem)
renameField.stringValue = "Cancelled"
_ = renameRow.control(renameField, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
try expect(renameStore.clocks[0].name == "🏡 Дом, любимый дом", "cancel preserves title")
print("PASS rename editor action, arbitrary text, comma, emoji, coordinates and cancel")

renameStore.rename(renameStore.clocks[0].id, to: "")
try expect(renameStore.clocks[0].full == seattle.fullName, "empty label restores original city")
renameStore.rename(renameStore.clocks[0].id, to: "Office")
let renamedReload = ClockStore(directory: dir.appendingPathComponent("rename-ui"), catalog: catalog)
renamedReload.rename(renamedReload.clocks[0].id, to: "   ")
try expect(renamedReload.clocks[0].full == seattle.fullName, "original title survives restart")
print("PASS clearing custom label restores original city after restart")

NSApp.mainMenu = makeMainMenu()
try expect(NSApp.mainMenu!.items[1].submenu!.items.contains { $0.action == NSSelectorFromString("paste:") && $0.keyEquivalent == "v" && $0.keyEquivalentModifierMask == .command }, "Edit menu is separate from application menu")
let editorWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
editorWindow.contentView = renameRow
_ = renameItem.target?.perform(renameItem.action!, with: renameItem)
let editor = renameField.currentEditor() as! NSTextView
renameRow.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: renameField))
try expect(renameRow.isRenaming, "auxiliary window focus loss does not finish rename")
editor.selectAll(nil)
editor.insertText("🏡", replacementRange: editor.selectedRange())
_ = renameRow.control(renameField, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
try expect(renameStore.clocks[0].full == "🏡", "field editor accepts emoji insertion")
print("PASS standard editing menu and field-editor emoji insertion")

_ = renameItem.target?.perform(renameItem.action!, with: renameItem)
renameField.stringValue = "Saved on close"
renameRow.finishEditing()
try expect(!renameRow.isRenaming && renameStore.clocks[0].full == "Saved on close", "closing panel commits and ends rename")
print("PASS panel-close editing cleanup")

for (identifier, expected) in [("en_US@rg=ruzzzz", "15.12"), ("ru_RU", "15.12"), ("en_GB", "15/12"), ("en_US", "12/15")] {
    let locale = Locale(identifier: identifier)
    let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
    let numeric = TZTime.dateString(format: .dateOnly, at: date, locale: locale)
    try expect(numeric == expected, "regional numeric date: \(identifier)")
    for _ in 0..<2 {
        _ = TZTime.time(in: "UTC", at: date, twentyFourHour: true)
        try expect(TZTime.dateString(format: .compact, at: date, locale: locale).hasSuffix(numeric), "compact preserves regional date")
        try expect(TZTime.dateString(format: .full, at: date, locale: locale).contains(numeric), "full preserves regional date")
    }
}
print("PASS consistent numeric dates across display modes and mixed language/region locales")

_ = renameItem.target?.perform(renameItem.action!, with: renameItem)
let closingEditor = renameField.currentEditor() as! NSTextView
closingEditor.selectAll(nil)
closingEditor.insertText("Live editor text", replacementRange: closingEditor.selectedRange())
renameRow.finishEditing()
try expect(renameField.currentEditor() == nil && !(editorWindow.firstResponder is NSTextView), "closing detaches field editor")
try expect(renameStore.clocks[0].full == "Live editor text", "closing saves live editor text")
print("PASS field editor detached and live text saved on close")

let moscow = Clock(city: catalog.search("Moscow")[0])
renameStore.clocks = [moscow]
renameStore.rename(moscow.id, to: moscow.full)
try expect(renameStore.clocks[0] == moscow, "unchanged Moscow label preserves short name")
let unchangedRow = ClockRowView(store: renameStore, clock: moscow)
let unchangedField = descendants(unchangedRow, of: NSTextField.self).first { $0.delegate === unchangedRow }!
let unchangedItem = unchangedField.menu!.items[0]
_ = unchangedItem.target?.perform(unchangedItem.action!, with: unchangedItem)
_ = unchangedRow.control(unchangedField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
try expect(renameStore.clocks[0].name == "Moscow", "Enter without editing preserves Moscow")
print("PASS unchanged rename preserves original short name")

let background = PanelBackgroundView(frame: NSRect(x: 0, y: 0, width: 280, height: 500))
background.layout()
try expect(background.maskImage?.size == background.bounds.size, "backdrop has rounded mask")
background.setFrameSize(NSSize(width: 280, height: 600))
background.layout()
try expect(background.maskImage?.size == background.bounds.size, "backdrop mask follows panel resize")
print("PASS visual-effect mask size and resize")

search.stringValue = "London"
searchController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
searchController.finishEditing()
try expect(search.stringValue.isEmpty, "panel close clears search")
try expect(descendants(searchRoot, of: NSButton.self).allSatisfy { $0.action != NSSelectorFromString("selectMatch:") }, "panel close removes search results")
settle()
let sliderLabels = descendants(slider, of: NSTextField.self)
let topText = sliderLabels[0].alignmentRect(forFrame: sliderLabels[0].frame)
for label in sliderLabels.dropFirst() {
    let bottomText = label.alignmentRect(forFrame: label.frame)
    try expect(abs(topText.minY - (slider.bounds.height - bottomText.maxY)) < 0.1, "equal slider outer text insets")
}
print("PASS search reset on close and balanced slider label insets")

