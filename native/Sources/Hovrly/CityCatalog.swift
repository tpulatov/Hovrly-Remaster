import Foundation

/// Offline city catalog (GeoNames cities15000, pop ≥ 150k), replacing the original app's remote MySQL.
final class CityCatalog {
    static let shared = CityCatalog()

    private(set) var cities: [City] = []
    private lazy var index = cities.map { city in
        (city: city,
         names: [city.name, city.russian, city.alt].compactMap { $0 }.joined(separator: "|")
            .split(separator: "|").map { normalized(String($0)) },
         context: normalized([city.country, city.region, city.timezone].compactMap { $0 }.joined(separator: " ")))
    }

    init(urls suppliedURLs: [URL]? = nil) {
        // NOTE: deliberately NOT using Bundle.module — its accessor calls
        // fatalError() when the bundle is missing (e.g. in a hand-made .app),
        // which no amount of try? can catch. Direct file lookups instead.
        let exec_dir = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()

        let urls: [URL] = [
            // .app: Contents/Resources/Cities.json
            Bundle.main.resourceURL.map { $0.appendingPathComponent("Cities.json") },
            // .app: SPM bundle copied into Contents/Resources
            Bundle.main.resourceURL.map { $0.appendingPathComponent("hovrly-swift_Hovrly.bundle/Contents/Resources/Cities.json") },
            // bare binary next to SPM bundle (.build/release/…)
            exec_dir.appendingPathComponent("hovrly-swift_Hovrly.bundle/Contents/Resources/Cities.json"),
            exec_dir.appendingPathComponent("Cities.json"),
        ].compactMap { $0 }

        for url in suppliedURLs ?? urls {
            if let data = try? Data(contentsOf: url),
               let loaded = try? JSONDecoder().decode([City].self, from: data),
               !loaded.isEmpty {
                cities = loaded
                return
            }
        }
        cities = []   // search will just report "Not found"; app stays alive
    }

    private func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Never infer a renamed city's location from its timezone alone.
    func location(for clock: Clock) -> City? {
        let matches = cities.filter { city in
            guard city.timezone == clock.timezone else { return false }
            if normalized(city.fullName) == normalized(clock.full) { return true }
            let names = [city.name, city.russian, city.alt].compactMap { $0 }.joined(separator: "|").split(separator: "|")
            let title = normalized(clock.full.components(separatedBy: ",")[0])
            let country = clock.full.components(separatedBy: ",").dropFirst().last?.trimmingCharacters(in: .whitespaces)
            return (country == nil || country == city.country) && names.contains { normalized(String($0)) == title }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Every query token must match. Exact names precede prefixes and substrings.
    func search(_ rawQuery: String, limit: Int = 8) -> [City] {
        let tokens = normalized(rawQuery).split { $0.isWhitespace || $0 == "," }.map(String.init)
        guard !tokens.isEmpty, limit > 0 else { return [] }
        var scored: [(score: Int, city: City)] = []
        for (city, names, context) in index {
            guard tokens.allSatisfy({ token in
                names.contains { $0.contains(token) } ||
                    (token.count == 2 ? normalized(city.country) == token : context.contains(token))
            }) else { continue }
            let needle = tokens.joined(separator: " ")
            let score = names.contains(needle) ? 0 : names.contains(where: { $0.hasPrefix(needle) }) ? 1 : 2
            scored.append((score, city))
        }
        return scored
            .sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                if $0.city.population != $1.city.population { return $0.city.population > $1.city.population }
                return $0.city.name < $1.city.name
            }
            .prefix(limit)
            .map(\.city)
    }
}
