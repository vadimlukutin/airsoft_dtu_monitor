# История версий / Version history

## 0.3.14 · билд / build 25 · 2026-11-30

- На вкладке «Сессии» можно открыть текущую или сохранённую запись и прочитать текстовый лог.
- В каждой сессии доступны графики напряжения, температуры MOSFET и тока по времени. Кнопка экспорта сохраняет выбранную сессию как YAML.
- Новые сессии сохраняются в отдельных файлах `.yaml` и восстанавливаются после перезапуска. Прежний текстовый журнал доступен в списке как архив.

### English

- The Sessions tab lists active and saved recordings and opens their timestamped logs.
- Each session shows voltage, MOSFET temperature, and current over time and can be exported as YAML.
- New sessions are stored in separate `.yaml` files and restored after restart. The previous text log is available in the session list as an archive.
