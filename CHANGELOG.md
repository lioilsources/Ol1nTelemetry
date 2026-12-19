# Changelog

## 0.3.1

- `telemetryTrackCallProblems` nehlásí události LiveOps (`core_action`,
  `review_requested`, `store_review_link`…) jako „never sent“: posílá je
  balíček `ol1n_liveops` přes `meter`, ne kód appky v `lib/`. Seznam je v
  `TelemetryLiveOps.packageEvents`.

## 0.3.0

- `app_open` s `day_first: true` nese kohortu: `install_week` (týden prvního
  spuštění s měřením, `TelemetryCalendar.week`) a `day_index` (dny od něj,
  strop 400). Dává retenci D*n* po týdenních kohortách bez identifikátoru
  (LIVEOPS D10). U instalací starších než měření (`days_band: pre`) chybí.
- `IntProp.optional`, `TelemetryCalendar.monday`.
- **Pro appky při přechodu z 0.2.0:** v `docs/telemetry.md` doplnit do
  `app_open` řádky `install_week` a `day_index` (test z testovací sady to
  jinak nahlásí) a totéž do politiky soukromí, pokud vypisuje vlastnosti.
- Protokol v1 beze změny.

## 0.2.0

- `app_open` nese `day_first`, `week_first` a `month_first`: první `app_open`
  zařízení v místním dni, týdnu (od pondělí) a měsíci. Dávají DAU, WAU a MAU
  bez identifikátoru. Nový klíč úložiště `telemetry_last_open_day`.
- `TelemetryCalendar` (den, týden, měsíc jako čísla; čisté funkce).
- `TelemetryDictionary.liveOps(...)` a `TelemetryLiveOps`: sdílený slovník
  pro `ol1n_liveops` (`core_action`, `paywall_view`, `review_requested`,
  `store_review_link`, `drop_seen`, `drop_open`, `notif_optin`, `notif_open`)
  a společná vlastnost `tier`. Volitelné, appka ho zapíná sama.
- **Pro appky při přechodu z 0.1.0:** v `docs/telemetry.md` doplnit tři nové
  řádky do `app_open` (test z testovací sady to jinak nahlásí) a stejné tři
  vlastnosti do politiky soukromí, pokud vypisuje vlastnosti jednotlivě.
- Protokol v1 beze změny; příjemce nové vlastnosti přijímá jako booleany.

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
