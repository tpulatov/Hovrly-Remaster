# 1.1

## English

- Optimized time display in 12-hour format.

## Русский

- Оптимизация отображения времени в 12-часовом формате.

# 1.0

## English

First native macOS remaster, compared with the original [Hovrly](https://github.com/tarutin/hovrly):

- Replaced Electron with Swift/AppKit, without third-party dependencies. Requires macOS 13 or newer.
- Replaced remote city lookup with an offline GeoNames catalog: 4,105 cities, English/Russian aliases, coordinates, multiple results and keyboard selection.
- Replaced the fixed 04:00–21:00 sun/moon rule with local solar calculation, including polar day/night. Old entries without identifiable coordinates keep the fixed-time fallback.
- Added English/Russian UI and five menu-bar date formats using regional date conventions.
- Preserved editable clock labels, emoji, compact names, visibility toggles, drag sorting and time preview; preview handles daylight-saving transitions.
- Isolated native settings from Electron, with a one-time import and backup. Stable clock IDs keep duplicate labels independent.
- Added scrolling for long lists and screen-bounded panel layout.
- Added app/DMG packaging and separate prerelease/release workflows with SHA-256 checksums.

Builds are ad-hoc signed, not Apple-notarized. Downloaded copies may trigger Gatekeeper. Asset names identify the CPU architecture; the current workflow builds for its macOS runner, not a universal binary.

## Русский

Первый нативный ремастер для macOS. Отличия от оригинального [Hovrly](https://github.com/tarutin/hovrly):

- Electron заменён на Swift/AppKit без сторонних зависимостей. Требуется macOS 13 или новее.
- Вместо удалённого поиска — офлайн-каталог GeoNames: 4 105 городов, русские и английские названия, координаты, несколько результатов и выбор с клавиатуры.
- Фиксированное правило солнца/луны 04:00–21:00 заменено локальным расчётом положения Солнца с учётом полярного дня и ночи. Для старых часов без определимых координат сохранено резервное правило.
- Добавлены русский и английский интерфейсы, пять форматов даты в меню-баре с учётом региона.
- Сохранены произвольные подписи, эмодзи, сокращённые названия, переключение видимости, сортировка перетаскиванием и предпросмотр времени. Предпросмотр учитывает переходы на летнее и зимнее время.
- Настройки отделены от Electron; предусмотрены однократный импорт и резервная копия. Постоянные ID позволяют независимо работать с одинаковыми подписями.
- Добавлены прокрутка длинного списка и ограничение панели размерами экрана.
- Добавлены упаковка app/DMG и отдельные workflow предварительных и стабильных релизов с контрольными суммами SHA-256.

Сборки подписаны ad-hoc, но не нотариализованы Apple. Скачанное приложение может вызвать предупреждение Gatekeeper. Архитектура процессора указана в названии файла; workflow собирает под архитектуру своего macOS runner, а не универсальный бинарник.
