# Howrly-Remaster — native macOS app

Native macOS menu-bar timezone clocks — a Swift/AppKit rewrite of [hovrly](https://github.com/tarutin/hovrly) (Electron). macOS 13+, no third-party dependencies. Run commands below from `native/`.

## Why

| | Electron (original) | Swift (this) |
|---|---|---|
| Bundle | 342 MB | **under 2 MB** |
| City search | remote MySQL | **offline (GeoNames, 4105 cities)** |

Memory and launch-time measurements have not been repeated for this build.

English/Russian UI, system-localized dates with five formats, compact names and a 24h toggle.

Settings belong to `~/Library/Application Support/HovrlySwift/settings.json`.
On first launch only, Electron settings are imported from
`~/Library/Application Support/Hovrly/settings.json`; the original bytes are kept as
`HovrlySwift/import-backup.json`. The Electron file is never written. Each clock has
a persistent ID independent of its editable title. Unreadable settings are not overwritten.
To return to Electron, simply open it: its settings are untouched. Do not copy the native
file back over Electron's file.

## Build

    swift build -c release

## Regression checks (CommandLineTools, no Xcode required)

    bash test.sh

Checks import/backup, persistence, stable IDs, duplicate names, corrupt data, DST,
AppKit row reuse, editing, highlight geometry and long-list scrolling. Uses temporary
settings and an off-screen window; does not launch the app or send input events.

## Bundle as .app

    ./make_app.sh    # creates Howrly-Remaster.app + dmg

Version lives in `VERSION` as `major.minor` (currently `1.0`).
GitHub Actions **Build** runs on pushes to `master` or manually, tests and packages
the app, and publishes a numbered prerelease. **Release** runs only on a pushed tag
such as `v1.0`, checks it against `VERSION`, and publishes a stable release.
Both attach the app ZIP, DMG and SHA-256 checksums. See [CHANGELOG](../CHANGELOG.md)
for English/Russian release notes. Stable tags must be created explicitly.

The bundle includes the original Hovrly icon and an ad-hoc signature for local use.
This is not an Apple Developer ID signature or notarization: a downloaded copy may
trigger Gatekeeper. Public distribution without that warning requires Developer ID
signing and Apple notarization (paid Apple Developer Program). No certificate is
needed to build and use your own local copy.

## Layout

- `Sources/Hovrly/main.swift` — entry point, NSApplication setup
- `Sources/Hovrly/StatusBarController.swift` — menu-bar title, tick, popover/menu
- `Sources/Hovrly/PopoverController.swift` — popover UI (search, clock rows, slider, settings)
- `Sources/Hovrly/ClockStore.swift` — isolated settings/import, typed change signals, TZ time math
- `Sources/Hovrly/CityCatalog.swift` — offline city search
- `Sources/Hovrly/City.swift` — models
- `Sources/Hovrly/Resources/Cities.json` — GeoNames cities15000 (pop ≥ 150k), with language-tagged aliases

## Features

- Menu-bar title: only clocks with the eye icon enabled; fallback clock icon if no text remains
- Popover: up to eight offline search results, English/Russian aliases and diacritic-insensitive matching
- Choose a city with ↑/↓ then Enter, or click a result; country/region distinguishes namesakes
- Arbitrary display labels (including emoji): double-click a city name or right-click → Rename; Enter commits, Esc reverts; coordinates are preserved
- Drag rows to reorder
- Scrollable clock list; panel follows the status item and fits the screen
- Time slider: scrub to see any city's time at any minute of the day
- Sun/moon badges computed locally from solar elevation, city coordinates and the selected instant; includes polar day/night, no network or setting required
- Settings: 24-hour time, five date formats, compact names, actual launch-at-login status
- Right-click the status item for About/Quit

## Data attribution

City data: [GeoNames](https://www.geonames.org/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/),
filtered to population ≥150,000 and converted to JSON. Russian and English aliases
come from language-tagged `alternateNamesV2`; historic and colloquial entries are excluded.
Where GeoNames has no Russian name, the original name is retained. Existing saved
clock titles are never renamed by catalog updates.

Latitude/longitude are bundled with every city and saved with new clocks. Existing
clocks recover coordinates only from an unambiguous catalog match. Renamed or
ambiguous old entries without coordinates retain the 04:00–21:00 fallback; re-add
their city to enable solar calculation. Renaming a new clock keeps its coordinates.
The solar horizon is -0.833° (average refraction and Sun radius); local terrain and
weather are not modeled, so transitions are approximate rather than an almanac guarantee.

Rebuild the bundled catalog with `python3 update_cities.py` (downloads GeoNames data,
including the ~200 MB alternate-names archive; no network is used by the app itself).
