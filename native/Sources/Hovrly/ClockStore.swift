import Foundation
import Combine
import ServiceManagement

enum TZTime {
    // UI and timer access stay on the main thread. Reuse one formatter, not one per row.
    private static let formatter = DateFormatter()

    static func time(in tz: String, at date: Date = .now, twentyFourHour: Bool) -> String {
        let f = formatter
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: tz)
        f.dateFormat = twentyFourHour ? "HH:mm" : "h:mm a"
        return f.string(from: date)
    }

    static func dateString(format: DateFormat, at date: Date = .now, locale: Locale = .current) -> String {
        guard format != .timeOnly else { return "" }
        let f = formatter
        f.locale = locale
        f.timeZone = .current
        if format == .short {
            f.setLocalizedDateFormatFromTemplate("EEEMMMdd")
            return f.string(from: date)
        }
        // ICU can choose different separators for Md and EEMd in mixed
        // language/region locales. Derive every numeric variant from one pattern.
        f.setLocalizedDateFormatFromTemplate("yyyyMMdd")
        if format != .full {
            f.dateFormat = f.dateFormat.replacingOccurrences(of: #"[/\.\-\s,]*y+[/\.\-\s,]*"#, with: "", options: .regularExpression)
        }
        let numeric = f.string(from: date)
        guard format != .dateOnly else { return numeric }
        f.dateFormat = format == .full ? "EEEE" : "EEEEEE"
        return f.string(from: date) + ", " + numeric
    }

    static func hour(in tz: String, at date: Date = .now) -> Int {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz) ?? .current
        return c.component(.hour, from: date)
    }

    static func preview(minutes: Double, on date: Date = .now, calendar: Calendar = .current) -> Date {
        let m = min(1439, max(0, Int(minutes)))
        return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: date,
                             matchingPolicy: .nextTime, repeatedTimePolicy: .first) ?? date
    }
}

enum DateFormat: Int, CaseIterable { case full, short, compact, dateOnly, timeOnly }

enum L10n {
    static let ru = Locale.preferredLanguages.first?.hasPrefix("ru") ?? false
    static let addCity = ru ? "Добавить город…" : "Add a city…"
    static let notFound = ru ? "Не найдено" : "Not found"
    static let h24 = ru ? "24-часовой формат" : "24-hour time"
    static let compact = ru ? "Короткие названия городов" : "Compact city names"
    static let autoStart = ru ? "Запуск при входе" : "Launch at login"
    static let quit = ru ? "Выйти" : "Quit Howrly-Remaster"
    static let about = ru ? "О Howrly-Remaster" : "About Howrly-Remaster"
    static let dateFormat = ru ? "Формат дня и даты" : "Day & Date Format"
    static func segmentName(_ f: DateFormat) -> String {
        (ru ? ["Полный", "Кратко", "Компакт", "Дата", "Время"]
            : ["Full", "Short", "Compact", "Date", "Time"])[f.rawValue]
    }
}

/// The native app owns its file; Electron data is imported once, never modified.
final class ClockStore {
    enum Change { case clocks, format, login }
    static let shared = ClockStore()
    let changeSignal = PassthroughSubject<Change, Never>()
    private let url: URL
    private var writable = true
    private(set) var error: String?

    var clocks: [Clock] = ClockSettings.defaultClocks { didSet { save(.clocks) } }
    var twentyFourHour = true { didSet { save(.format) } }
    var compact = false { didSet { save(.format) } }
    var dateFormat: DateFormat = .compact { didSet { save(.format) } }
    var autoStart: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
                error = nil
            } catch { self.error = error.localizedDescription }
            changeSignal.send(.login)
        }
    }

    init(directory: URL? = nil, legacyURL: URL? = nil, catalog: CityCatalog = .shared) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = directory ?? support.appendingPathComponent("HovrlySwift")
        url = dir.appendingPathComponent("settings.json")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let exists = FileManager.default.fileExists(atPath: url.path)
            let source = exists ? url : (legacyURL ?? (directory == nil ? support.appendingPathComponent("Hovrly/settings.json") : nil))
            if let source, FileManager.default.fileExists(atPath: source.path) {
                let data = try Data(contentsOf: source)
                let s = try JSONDecoder().decode(Settings.self, from: data)
                clocks = s.clocks
                twentyFourHour = s.twentyfourhour != "off"
                compact = s.compact == "on"
                dateFormat = s.dateformat.flatMap(DateFormat.init(rawValue:)) ?? (s.date == "off" ? .timeOnly : .compact)
                guard Set(clocks.map(\.id)).count == clocks.count else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                if !exists { try data.write(to: dir.appendingPathComponent("import-backup.json"), options: .atomic) }
            }
        } catch {
            self.error = error.localizedDescription
            writable = false // Never overwrite unreadable user data with defaults.
        }
        for i in clocks.indices {
            if let city = catalog.location(for: clocks[i]) {
                if clocks[i].latitude == nil || clocks[i].longitude == nil {
                    clocks[i].latitude = city.latitude
                    clocks[i].longitude = city.longitude
                }
                if clocks[i].originalTitle == nil { clocks[i].originalTitle = city.fullName }
            }
        }
        save(.clocks) // Persist generated IDs and recovered coordinates.
    }

    func toggle(_ id: String) {
        guard let i = clocks.firstIndex(where: { $0.id == id }) else { return }
        clocks[i].tray.toggle()
    }

    func rename(_ id: String, to title: String) {
        guard let i = clocks.firstIndex(where: { $0.id == id }) else { return }
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != clocks[i].full else { return }
        var updated = clocks
        if updated[i].originalTitle == nil { updated[i].originalTitle = updated[i].full }
        updated[i].full = text.isEmpty ? updated[i].originalTitle! : text
        updated[i].name = text.isEmpty ? updated[i].full.components(separatedBy: ",")[0] : text
        clocks = updated
    }

    private func save(_ change: Change) {
        if writable {
            do {
                let s = Settings(clocks: clocks, twentyfourhour: twentyFourHour ? "on" : "off",
                                 compact: compact ? "on" : "off", date: dateFormat == .timeOnly ? "off" : "on", dateformat: dateFormat.rawValue)
                try JSONEncoder().encode(s).write(to: url, options: .atomic)
                error = nil
            } catch { self.error = error.localizedDescription }
        }
        changeSignal.send(change)
    }
}

private struct Settings: Codable {
    var clocks: [Clock]
    var twentyfourhour: String?
    var compact: String?
    var date: String?
    var dateformat: Int?
}
