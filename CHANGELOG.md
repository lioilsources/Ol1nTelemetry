# Changelog

## 0.1.0

První verze, vytažená z klienta Kirianu (`feat/telemetry`).

- `Telemetry` (statické API): `init`, `track`, `screen`, `feature`, `flow`,
  `activation`, `errorShown`, `lockedTap`, `setEnabled`, `isEnabled`,
  `isConfigured`, `setTesterDevice`, `suspend`/`resume`, ruční háčky
  `appPaused`/`appResumed`/`appQuitting`, `flush`.
- Fronta do 500 událostí, dávky po 50, odeslání na 30s časovači a po
  `session_pause`, relace s pravidlem 30 minut, pásma včetně `pre`.
- Pořadí `i` v relaci, `session_band_first`, `days_band_first`, `activation`,
  `feature_use`, `feature_snapshot` (3., 6. a 11. relace), `error_shown`,
  `locked_tap`, `screen_view`/`screen_leave`, kampaň v prvním `app_open`.
- Parkovaná událost: konec toku otevřeného při odchodu do pozadí.
- `TelemetryDictionary` s jádrem a rozšířením appky; typy `IntProp`,
  `BoolProp`, `EnumProp`, `CampaignProp`.
- `TelemetrySink`, `SinkResult`, `LogSink` (`TELEMETRY_DEBUG`),
  `CollectorSink` pro protokol v1 (`docs/protocol.md`, `testdata/`).
- `TelemetryStore`, `FileTelemetryStore`, `MemoryTelemetryStore`.
- `TelemetryNavigatorObserver` (názvy tras → výčet, neznámé `other`).
- Na webu prázdné (podmíněný import).
- Testovací sada `package:ol1n_telemetry/testing.dart`.
- Dolní mez Dart 3.11.0 / Flutter 3.41.0.
