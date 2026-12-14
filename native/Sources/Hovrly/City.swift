import Foundation

// MARK: - Model

struct City: Codable, Identifiable, Equatable {
    var id: String { geonameID ?? timezone + "/" + name }

    let name: String
    let country: String
    let timezone: String
    let population: Int
    let alt: String?
    let geonameID: String?
    let russian: String?
    let region: String?
    var latitude: Double? = nil
    var longitude: Double? = nil

    var fullName: String { [name, region, country.isEmpty ? nil : country].compactMap { $0 }.joined(separator: ", ") }
    var searchTitle: String {
        [L10n.ru ? (russian ?? name) : name, region, country].compactMap { $0 }.joined(separator: ", ")
    }

    enum CodingKeys: String, CodingKey {
        case name = "n"
        case country = "c"
        case timezone = "t"
        case population = "p"
        case alt = "a"
        case geonameID = "i", russian = "r", region = "g"
        case latitude = "lat", longitude = "lon"
    }

    init(name: String, country: String, timezone: String, population: Int = 0, alt: String? = nil) {
        self.name = name
        self.country = country
        self.timezone = timezone
        self.population = population
        self.alt = alt
        geonameID = nil
        russian = nil
        region = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        country = try c.decode(String.self, forKey: .country)
        timezone = try c.decode(String.self, forKey: .timezone)
        population = try c.decodeIfPresent(Int.self, forKey: .population) ?? 0
        alt = try c.decodeIfPresent(String.self, forKey: .alt)
        geonameID = try c.decodeIfPresent(String.self, forKey: .geonameID)
        russian = try c.decodeIfPresent(String.self, forKey: .russian)
        region = try c.decodeIfPresent(String.self, forKey: .region)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
    }

    static func == (lhs: City, rhs: City) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Store

/// A user's clock entry: a city plus per-clock UI state.
struct Clock: Codable, Identifiable, Equatable {
    let id: String

    var name: String      // short display name (tray label fallback)
    var full: String      // editable display title
    var timezone: String
    var tray: Bool        // shown in the menu-bar title
    var latitude: Double? = nil
    var longitude: Double? = nil

    init(id: String = UUID().uuidString, name: String, full: String, timezone: String, tray: Bool) {
        self.id = id
        self.name = name
        self.full = full
        self.timezone = timezone
        self.tray = tray
    }

    var originalTitle: String? = nil

    init(city: City) {
        self.init(name: city.name, full: city.fullName, timezone: city.timezone, tray: false)
        latitude = city.latitude
        longitude = city.longitude
        originalTitle = city.fullName
    }

    func isDay(at date: Date) -> Bool {
        if let latitude, let longitude,
           let day = Daylight.isDay(at: date, latitude: latitude, longitude: longitude) { return day }
        return (4..<21).contains(TZTime.hour(in: timezone, at: date))
    }

    enum CodingKeys: String, CodingKey { case id, name, full, timezone, tray, latitude, longitude, originalTitle }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decode(String.self, forKey: .name)
        full = try c.decode(String.self, forKey: .full)
        timezone = try c.decode(String.self, forKey: .timezone)
        guard TimeZone(identifier: timezone) != nil else {
            throw DecodingError.dataCorruptedError(forKey: .timezone, in: c, debugDescription: "Invalid timezone")
        }
        if let flag = try? c.decode(Bool.self, forKey: .tray) { tray = flag }
        else { tray = try c.decode(Int.self, forKey: .tray) != 0 }
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        originalTitle = try c.decodeIfPresent(String.self, forKey: .originalTitle)
    }
}

enum ClockSettings {
    static let defaultClocks: [Clock] = [
        Clock(name: "Berlin", full: "Berlin, DE", timezone: "Europe/Berlin", tray: true),
        Clock(name: "New York", full: "New York, US", timezone: "America/New_York", tray: true),
    ]
}
