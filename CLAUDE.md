# Ol1nTelemetry

## Účel
Flutter balíček `ol1n_telemetry`: anonymní měření používání pro všechny appky ol1n. Bez trvalého identifikátoru, bez SDK třetích stran, jen Flutter SDK. Události kontroluje proti slovníku appky a posílá je protokolem v1 příjemci (StoreMetrics). Appky ho berou přes git závislost s `ref` na tag (aktuálně `v0.3.1`).

## Build a test (gate = CI)
```
flutter pub get && flutter analyze && flutter test
cd example && flutter pub get && flutter test --dart-define=TELEMETRY_DEBUG=true   # vzorová appka a slovník
```
CI běží na Flutteru 3.41.0 (dolní mez) i na aktuálním stable. Balíček nesmí chtít Dart 3.12 (mez `sdk: ">=3.11.0 <4.0.0"`).

## Mapa
- `lib/ol1n_telemetry.dart` — veřejné API; `lib/src/`: `telemetry.dart` (fasáda), `engine.dart` (relace, pásma, kohorty), `dictionary.dart` (`TelemetryDictionary`, `TelemetryLiveOps`, `TelemetryCalendar`), `event.dart`, `sink.dart` (`CollectorSink`), `store.dart` (offline fronta), `navigator_observer.dart`, `platform/` (`io.dart`, `stub.dart` pro web)
- `lib/testing.dart` — testovací sada pro appky (kontrola shody slovníku a `docs/telemetry.md`)
- `docs/protocol.md` — protokol v1 (obálka, událost, odpovědi, chování klienta); `testdata/` + `cases.json` — sdílené případy pro příjemce
- `example/` — vzorová appka, `telemetry_dictionary.dart` a `docs/telemetry.md`
- `CHANGELOG.md` — změny po verzích, včetně kroků pro appky při přechodu

## Invarianty
- Žádný trvalý identifikátor; relace má náhodné ID jen v paměti; kohorty se počítají v zařízení a ven jdou jen pásma.
- Jen výčty, pásma a čísla: žádný volný text, jméno ani model zařízení.
- Bez `TELEMETRY_KEY` a `https` `TELEMETRY_HOST` se nevytvoří sink: žádný zápis, žádné síťové volání.
- Appka na měření nečeká (krátké timeouty, chyby se zahodí); offline fronta do 500 událostí; na webu je vše prázdné.
- Měření appku neřídí. Dětské appky (`kids: true`) neměří.
- Změna protokolu = nové `v` a nová cesta (`/v2/batch`), zapsat do `docs/protocol.md`, `CHANGELOG.md` a `shared/infra.md`.
- Nové vydání = nový tag a zápis v `CHANGELOG.md`; změna slovníku vyžaduje úpravu `docs/telemetry.md` v každé appce.

## Kam dál
- Instalace, zásady, API, slovník, LiveOps: `README.md`; protokol: `docs/protocol.md`
