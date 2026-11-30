# DTU Monitor

[English](#english) · [Русский](#русский) · [История версий / Version history](CHANGELOG.md)

## English

DTU Monitor is a Flutter app for reading telemetry, managing settings, and recording diagnostic logs from compatible airsoft DTUs over Bluetooth LE. The currently supported controller is the **T238 DTU V2.0**, with advertised names `T238DTU` and `DTU_EXP_V2`.

T238 resources: [Official website](https://t238.net/) · [DTU V2.0 Bluetooth manual](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual).

- **Readings** shows voltage, MOSFET temperature, motor current, and estimated input power. Power is calculated from voltage and current reported by the controller, which may have been sampled at different times.
- **Settings** reads the controller configuration and verifies supported changes.
- **Sessions** keeps a history of diagnostic recordings. Open a session to read its log, view telemetry charts, or export it as YAML. Optical sensor readouts require the controller's sensor monitor. Enable it with the motor physically disconnected.

| Directory | Purpose |
| --- | --- |
| [`app/`](app/) | Flutter application for Android, macOS, Windows, and Linux |
| [`ui_kit/`](ui_kit/) | Shared Flutter widgets |

From the repository root:

```sh
cd app
flutter pub get
flutter run
```

Build commands from `app/`:

| Platform | Command |
| --- | --- |
| Android | `./scripts/build.sh` |
| macOS | `flutter build macos --release` |
| Windows | `flutter build windows --release` |
| Debian | `./scripts/build-linux.sh --deb` |
| Fedora | `./scripts/build-linux.sh --rpm` |

The Linux packages must be built on Linux and use BlueZ at runtime. The macOS build requires macOS and Xcode. See the [application README](app/README.md) for platform prerequisites and packaging details.

### Downloads · 0.3.15 (build 26)

- [Android APK](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_android.apk?raw=true)
- [macOS ZIP (Apple Silicon + Intel)](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_macos.zip?raw=true)
- [Windows ZIP (x64)](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_windows_x64.zip?raw=true)
- Debian DEB — [amd64](downloads/v0.3.15/dtu-monitor_0.3.15-26_amd64.deb?raw=true) · [ARM64](downloads/v0.3.15/dtu-monitor_0.3.15-26_arm64.deb?raw=true)
- Fedora RPM — [x86_64](downloads/v0.3.15/dtu-monitor-0.3.15-26.x86_64.rpm?raw=true) · [ARM64](downloads/v0.3.15/dtu-monitor-0.3.15-26.aarch64.rpm?raw=true)

On Windows, extract the entire ZIP before running `airsoft_dtu_monitor.exe`. Bluetooth has not yet been tested on a physical DTU from Windows or Linux ARM64.

### Why use DTU Monitor?

- Use the same telemetry, settings, and diagnostic workflow on Android, macOS, Windows, and Linux.
- Start a debug session with a snapshot, record changes with timestamps, and export the session as YAML for comparison or support.
- Read back supported settings after writing them to see what the controller actually saved.
- Reconnect automatically after a Bluetooth interruption.

### Tested hardware

The physical test unit was a **T238 DTU V2 EXP (V2.0 Bluetooth)** for a V2 gearbox, advertised as `DTU_EXP_V2`. The test board carries the PCB marking `FFFF202210`. Bench testing with the macOS app covered Bluetooth connection, telemetry, trigger readings, and the cycle counter. `T238DTU` is also recognized by the scanner. Other hardware revisions and firmware versions have not been verified on a physical unit.

### T238 troubleshooting

- **The older V2.0 board cannot be found over Bluetooth.** The older T238 manual describes a 30-second window after power-up. If that window expires on your board, power-cycle the DTU and start scanning promptly. [T238 V2.0 manual](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual)
- **The newer manufacturer app cannot find a V2 EXP.** T238 says to check the advertised name in its legacy app and use `DTU_EXP_V2` for the V2 EXP. Disconnect from the legacy app before scanning again. DTU Monitor also recognizes `T238DTU`. [T238 naming guide](https://t238.net/blogs/dtu-failure/renaming-your-dtu-exp)
- **The trigger or selector responds intermittently.** T238 recommends checking the battery connector and trying a known-good compatible battery. [T238 FAQ](https://t238.net/pages/why-are-triggers-and-selectors-not-effective-in-all-cases)
- **An input does not change in the sensor monitor.** T238 lists a sensor fault or an installation issue as possible causes. If the selector responds but both the trigger and Bluetooth fail on a V2.0, T238 documents an inter-board connection fault as one possible cause. [T238 troubleshooting manual](https://t238.net/blogs/v2/dtu-troubleshooting-manual)

#### Field report: sector gear sensor stops responding after assembly

On one T238 DTU V2.0, the red `Gear Sensor` indicator changed state with the gearbox open, then stopped responding once the gearbox was assembled. The owner moved the sensor slightly closer to the sector gear and placed two layers of 2 mm-thick double-sided foam tape underneath it. After reassembly, the indicator responded again. The purple `Gear Led` stayed on in this case, so the owner used the red `Gear Sensor` to verify the change.

This resolved the sensor detection issue on that unit. Later missed shots in single-fire mode were still observed, and their cause was not established.

DTU Monitor is an independent project. The repository does not include the manufacturer's APK or firmware.

License: [MIT](LICENSE).

## Русский

DTU Monitor — приложение на Flutter для чтения телеметрии, управления настройками и записи диагностического журнала совместимых страйкбольных DTU по Bluetooth LE. Сейчас поддерживается **T238 DTU V2.0** с именами Bluetooth `T238DTU` и `DTU_EXP_V2`.

Материалы T238: [официальный сайт](https://t238.net/) · [руководство DTU V2.0 Bluetooth](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual).

- **Показания** — напряжение, температура MOSFET, ток мотора и оценка входной мощности. Приложение рассчитывает мощность по напряжению и току из отчёта платы. Эти значения могли быть измерены в разное время.
- **Настройки** — чтение конфигурации платы и проверка поддерживаемых изменений.
- **Сессии** — история диагностических записей. В каждой сессии доступны текстовый лог, графики телеметрии и экспорт в YAML. Показания оптических датчиков доступны в стендовом режиме. Включай его с физически отключённым мотором.

| Папка | Содержание |
| --- | --- |
| [`app/`](app/) | Flutter-приложение для Android, macOS, Windows и Linux |
| [`ui_kit/`](ui_kit/) | Общие Flutter-виджеты |

Команды из корня репозитория:

```sh
cd app
flutter pub get
flutter run
```

Команды сборки из `app/`:

| Платформа | Команда |
| --- | --- |
| Android | `./scripts/build.sh` |
| macOS | `flutter build macos --release` |
| Windows | `flutter build windows --release` |
| Debian | `./scripts/build-linux.sh --deb` |
| Fedora | `./scripts/build-linux.sh --rpm` |

Пакеты для Linux собираются на Linux и используют BlueZ. Для сборки macOS нужны Mac и Xcode. Зависимости и детали упаковки описаны в [README приложения](app/README.md).

### Скачать · 0.3.15 (билд 26)

- [Android APK](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_android.apk?raw=true)
- [macOS ZIP (Apple Silicon + Intel)](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_macos.zip?raw=true)
- [Windows ZIP (x64)](downloads/v0.3.15/dtu_monitor_v0.3.15_b26_windows_x64.zip?raw=true)
- Debian DEB — [amd64](downloads/v0.3.15/dtu-monitor_0.3.15-26_amd64.deb?raw=true) · [ARM64](downloads/v0.3.15/dtu-monitor_0.3.15-26_arm64.deb?raw=true)
- Fedora RPM — [x86_64](downloads/v0.3.15/dtu-monitor-0.3.15-26.x86_64.rpm?raw=true) · [ARM64](downloads/v0.3.15/dtu-monitor-0.3.15-26.aarch64.rpm?raw=true)

На Windows распакуй ZIP целиком и запусти `airsoft_dtu_monitor.exe`. Подключение к физической DTU под Windows и Linux ARM64 пока не проверяли.

### Преимущества DTU Monitor

- Один интерфейс для телеметрии, настроек и диагностики на Android, macOS, Windows и Linux.
- Дебаг сохраняет начальный и конечный снимки, записывает изменения с отметками времени и позволяет экспортировать сессию в YAML для сравнения или обращения в поддержку.
- После записи поддерживаемой настройки приложение перечитывает её и показывает значение, которое вернула плата.
- После обрыва Bluetooth приложение автоматически пытается восстановить соединение.

### На какой плате проверяли

Физические тесты проводились на **T238 DTU V2 EXP (V2.0 Bluetooth)** для гирбокса V2. Имя платы при поиске — `DTU_EXP_V2`. На текстолите проверенной платы видна маркировка `FFFF202210`. В macOS-приложении проверяли подключение, чтение телеметрии, положение спуска и счётчик циклов. Поиск также распознаёт имя `T238DTU`. Другие ревизии платы и версии прошивки на физическом устройстве не проверяли.

### T238 — вопросы и решения

- **Старая плата V2.0 не находится по Bluetooth.** В руководстве T238 для ранней версии указано окно в 30 секунд после подачи питания. Если на твоей плате это окно истекло, перезапусти питание DTU и сразу начни поиск. [Руководство T238 V2.0](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual)
- **Новое приложение производителя не видит V2 EXP.** T238 рекомендует проверить имя платы в старом приложении и для V2 EXP установить `DTU_EXP_V2`. Перед повторным поиском отключись от платы в старом приложении. DTU Monitor также распознаёт имя `T238DTU`. [Инструкция T238 по имени платы](https://t238.net/blogs/dtu-failure/renaming-your-dtu-exp)
- **Спуск или селектор срабатывает нестабильно.** T238 предлагает проверить контакт в разъёме аккумулятора и попробовать заведомо исправный совместимый аккумулятор. [FAQ T238](https://t238.net/pages/why-are-triggers-and-selectors-not-effective-in-all-cases)
- **В мониторе датчиков не меняется состояние входа.** Среди возможных причин T238 указывает неисправность датчика и проблему с установкой. Для V2.0, где селектор работает, но одновременно отказали спуск и Bluetooth, производитель описывает случай с нарушением контакта между двумя платами. [Руководство T238 по диагностике](https://t238.net/blogs/v2/dtu-troubleshooting-manual)

#### Практический случай: датчик секторной перестаёт работать после сборки

На одной T238 DTU V2.0 красный индикатор `Gear Sensor` менял состояние на открытом гирбоксе, а после сборки переставал реагировать. Владелец немного сместил датчик ближе к секторной шестерне и подложил под него два слоя двусторонней вспененной ленты толщиной 2 мм. После сборки индикатор снова менял состояние. Фиолетовый `Gear Led` в этом случае горел постоянно, поэтому для проверки использовали красный `Gear Sensor`.

На этой плате удалось восстановить считывание секторной шестерни. Позже на одиночных снова наблюдались пропуски. Их причина осталась неизвестной.

DTU Monitor — независимый проект. APK и прошивки производителя в репозитории отсутствуют.

Лицензия [MIT](LICENSE).
