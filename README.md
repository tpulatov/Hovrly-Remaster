<p align="center"><strong>English</strong> · <a href="README.ru.md">Русский</a></p>

<p align="center"><img src="docs/images/icon.svg" alt="Howrly-Remaster icon" width="88"></p>

<p align="center">
  <img src="docs/images/banner.svg" alt="Howrly-Remaster — Your team. Your time zones." width="100%">
</p>

<p align="center">
  Native menu-bar clocks for people in different time zones.<br>
  A Swift/AppKit remaster of <a href="https://github.com/tarutin/hovrly">Hovrly</a> for macOS.
</p>

<p align="center">
  <a href="https://github.com/tpulatov/Howrly-Remaster/releases/latest"><img src="https://img.shields.io/badge/download-v1.1-3478F6?style=flat-square" alt="Download v1.1"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-18181B?style=flat-square&logo=apple&logoColor=white" alt="macOS 13 or later">
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-18181B?style=flat-square" alt="Apple Silicon arm64">
  <img src="https://img.shields.io/badge/Swift-AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift and AppKit">
</p>

<p align="center">
  <a href="#download--install">Download</a> ·
  <a href="#a-few-clocks-one-glance">Features</a> ·
  <a href="CHANGELOG.md">Changelog · EN / RU</a> ·
  <a href="native/README.md">Build from source</a>
</p>

---

<p align="center">
  <img src="docs/images/app-showcase.png" alt="Staged view of Howrly-Remaster in light and dark appearances, with five city clocks and time preview" width="100%">
  <br>
  <sub>Light or dark. Your cities, one click away. Staged interface illustration.</sub>
</p>

## A few clocks. One glance.

Keep home, colleagues and friends on the same menu bar. Show only the clocks you
need, give them a name that means something to you, and drag them into order.

| | |
| :--- | :--- |
| **Built for macOS** | Native Swift/AppKit interface, light and dark appearance. No Electron or third-party dependencies. |
| **Find cities offline** | 4,105 cities with English and Russian search aliases. Pick from multiple results using the mouse or keyboard. |
| **Preview another time** | Scrub the slider to compare local times. Release it to return to now. |
| **Daylight, calculated locally** | Sun and moon badges follow the Sun’s position at each city, including polar day and night. No API calls. |
| **Make it yours** | Custom labels and emoji, compact menu-bar names, 12/24-hour time and five date formats. |
| **Keep your settings** | One-time import from the original Hovrly, with a backup. The original settings file is never modified. |

English and Russian interface. Date formatting follows your system locale.

## Download & install

**[Download the latest release →](https://github.com/tpulatov/Howrly-Remaster/releases/latest)**

1. Download the `.dmg` for **Apple Silicon (arm64)**.
2. Open the image and copy **Howrly-Remaster.app** to **Applications**.
3. Launch the app. Click the clock in your menu bar to open the panel.

Prefer a ZIP? The same release includes an `.app.zip` and SHA-256 checksums.
Requires **macOS 13 or newer**. The current prebuilt release is not a universal
binary and does not include an Intel build.

> **First launch:** builds are ad-hoc signed, not Apple-notarized. macOS may block
> a downloaded copy. After verifying that it came from this repository, use
> **System Settings → Privacy & Security → Open Anyway** if that option is offered.

## Small things worth knowing

- **Add a city:** type a name, select a result with ↑ / ↓, then press Enter. Clicking a result works too.
- **Rename:** double-click a city label, or right-click it and choose Rename. Emoji and arbitrary text are supported.
- **Save or cancel:** Enter saves a label; Esc cancels. Clearing the label restores the original city name.
- **Show in the menu bar:** toggle the eye beside a clock. Drag rows to change their order.
- **Look ahead:** hold and drag the time slider. All city clocks preview the same instant.

Daylight calculations use an approximate solar horizon, not local weather or
terrain. Old, renamed clocks whose coordinates cannot be recovered keep the
04:00–21:00 fallback; re-add their city to use solar calculation.

## Build it yourself

```sh
cd native
bash test.sh
./make_app.sh
```

Swift toolchain required; no third-party packages. See the
[native project guide](native/README.md) for settings, packaging and release workflows.

## Credits & license

Based on **[Hovrly](https://github.com/tarutin/hovrly)**.
Code is available under the [MIT license](LICENSE).

City data © [GeoNames](https://www.geonames.org/), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); filtered and converted
for offline use. [Data details →](native/README.md#data-attribution)
