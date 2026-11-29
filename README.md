# DTU Monitor

[English](#english) · [Русский](#русский)

## English

DTU Monitor is a Flutter app for reading telemetry, managing settings, and recording diagnostic logs from compatible airsoft DTUs over Bluetooth LE. The currently supported controller is the **T238 DTU V2.0**, with advertised names `T238DTU` and `DTU_EXP_V2`.

T238 resources: [Official website](https://t238.net/) · [DTU V2.0 Bluetooth manual](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual).

- **Readings** shows voltage, MOSFET temperature, motor current, and estimated input power. Power is calculated from voltage and current reported by the controller, which may have been sampled at different times.
- **Settings** reads the controller configuration and verifies supported changes.
- **Log** records snapshots, changes, and the controller's cycle counter in debug mode. Logs can be exported as plain text. Optical sensor readouts require the controller's sensor monitor. Enable it with the motor physically disconnected.

| Directory | Purpose |
| --- | --- |
| [`app/`](app/) | Flutter application for Android, macOS, and Linux |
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
| Debian | `./scripts/build-linux.sh --deb` |
| Fedora | `./scripts/build-linux.sh --rpm` |

The Linux packages must be built on Linux and use BlueZ at runtime. The macOS build requires macOS and Xcode. See the [application README](app/README.md) for platform prerequisites and packaging details.

DTU Monitor is an independent project. The repository does not include the manufacturer's APK or firmware.

License: [MIT](LICENSE).

## Русский

DTU Monitor — приложение на Flutter для чтения телеметрии, управления настройками и записи диагностического журнала совместимых страйкбольных DTU по Bluetooth LE. Сейчас поддерживается **T238 DTU V2.0** с именами Bluetooth `T238DTU` и `DTU_EXP_V2`.

Материалы T238: [официальный сайт](https://t238.net/) · [руководство DTU V2.0 Bluetooth](https://t238.net/blogs/dtu/t238-2-0-bluetooth-version-for-v2-gearbox-manual).

- **Показания** — напряжение, температура MOSFET, ток мотора и оценка входной мощности. Приложение рассчитывает мощность по напряжению и току из отчёта платы. Эти значения могли быть измерены в разное время.
- **Настройки** — чтение конфигурации платы и проверка поддерживаемых изменений.
- **Журнал** — снимки, изменения и счётчик циклов платы в режиме дебага. Журнал экспортируется в текстовый файл. Показания оптических датчиков доступны в стендовом режиме. Включай его с физически отключённым мотором.

| Папка | Содержание |
| --- | --- |
| [`app/`](app/) | Flutter-приложение для Android, macOS и Linux |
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
| Debian | `./scripts/build-linux.sh --deb` |
| Fedora | `./scripts/build-linux.sh --rpm` |

Пакеты для Linux собираются на Linux и используют BlueZ. Для сборки macOS нужны Mac и Xcode. Зависимости и детали упаковки описаны в [README приложения](app/README.md).

DTU Monitor — независимый проект. APK и прошивки производителя в репозитории отсутствуют.

Лицензия [MIT](LICENSE).
