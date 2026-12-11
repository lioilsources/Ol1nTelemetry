# Ol1nTelemetry

Anonymní měření používání pro Flutter appky ol1n. Jeden tenký klient
(`ol1n_telemetry`) pro všechny appky: bez trvalého identifikátoru, bez SDK
třetích stran, bez jakékoli závislosti kromě Flutter SDK. Události kontroluje
proti slovníku appky a posílá je protokolem v1 na vlastního příjemce
(StoreMetrics). Vznikl vytažením obecných částí z klienta Kirianu.

## Zásady (platí bez výjimek)

1. **Žádný trvalý identifikátor.** Relace má náhodné 128bitové ID jen v paměti;
   neodeslané události ho nesou ve frontě a po odeslání mizí.
2. **Kohorty se počítají v zařízení.** Ven jdou jen pásma: relace `1`, `2`,
   `3-5`, `6-10`, `11+`; dny `0`, `1`, `2-6`, `7-29`, `30+`, `pre`.
3. **Jen výčty, pásma a čísla.** Žádný volný text, jméno ani model zařízení.
4. **Jeden slovník na appku:** konstanta v kódu a `docs/telemetry.md`, test hlídá
   shodu. Co ve slovníku není, klient zahodí (v debug buildu spadne assert).
5. **Bez klíče se nic neposílá.** Bez `TELEMETRY_KEY` a `https`
   `TELEMETRY_HOST` se nevytvoří sink: žádná událost, žádný zápis na disk, žádné
   síťové volání. Lokální buildy, forky a testy jsou tiché.
6. **Appka na měření nikdy nečeká.** Všechno je synchronní a levné; odesílá se
   na 30s časovači a hned po `session_pause`, s krátkými timeouty; chyby se
   tiše zahodí.
7. **Offline fronta** do 500 událostí, nejstarší se zahazují; čas události je
   čas vzniku.
8. **Vypnuto znamená hned:** vypínač smaže frontu v paměti i v úložišti.
9. **Měření neřídí appku.** Logika appky z měření nic nečte.
10. **Na webu je všechno prázdné** (podmíněný import, žádné `dart:io`).

## Instalace

```yaml
dependencies:
  ol1n_telemetry:
    git:
      url: https://github.com/lioilsources/Ol1nTelemetry.git
      ref: v0.3.0
```

Vždy s `ref` na tag. Při vývoji vedle balíčku:

```yaml
dependency_overrides:
  ol1n_telemetry:
    path: ../Ol1nTelemetry
```

(`pubspec.lock` se `source: path` necommitovat.)

### Verze Dartu a Flutteru

Dolní mez: **Dart 3.11.0, Flutter 3.41.0** (`sdk: ">=3.11.0 <4.0.0"`,
`flutter: ">=3.41.0"`). CI balíčku běží na Flutteru 3.41.0 a na aktuálním
stable. Balíček nesmí chtít Dart 3.12.

Zjištěno z `.github/workflows/*.yml` a `pubspec.yaml` appek 14. 11. 2026:

| Repo | `sdk` v pubspec | Flutter v CI |
|---|---|---|
| Kiran/tyrian_mobile | `^3.11.1` | `3.41.x` |
| MirrorBooth/mirrorbooth | `^3.11.4` | `3.41.x` |
| DuolingoCards | `^3.10.7` | `3.41.x` |
| PoetryStream/poetry_stream | `^3.10.7` | `3.41.x` |
| DJfy | `^3.11.1` | `3.41.x` |
| puff | `^3.12.2` | `3.44.4` |
| Restyler | `^3.12.0` | `3.44.4` |
| storyteller/app, Kaceny, Papanek/app, AlienMatch/app | `^3.12.2` | `3.44.x` |
| HandWrittenStickers/handwritten_stickers | `^3.10.7` | `3.47.x` |
| BioDefenseRogue/immunorun | `^3.11.4` | `3.47.9` (`flutter-version-file`) |
| Webtoon/app, Hajanek/app, behanek, Translator/app | `^3.12.2` | stable bez verze |

Nejnižší Flutter, na kterém CI skutečně běží, je řada 3.41 (dnes 3.41.9 s
Dartem 3.11.5). Flutter 3.41.0 nese Dart 3.11.0, proto mez 3.11.0.

## Rychlý start

```dart
// lib/telemetry/telemetry_dictionary.dart
import 'package:ol1n_telemetry/ol1n_telemetry.dart';

const kAppVersion = '2.3.4'; // test hlídá shodu s pubspec.yaml

const kScreenRoutes = {'/': 'home', '/deck/:id': 'deck', '/settings': 'settings'};

final appDictionary = TelemetryDictionary(
  appVersion: kAppVersion,
  languages: {for (final l in AppLocalizations.supportedLocales) telemetryLocaleId(l)},
  screens: kScreenRoutes.values.toSet(),
  features: {'search', 'import', 'share'},
  errorKinds: {'network', 'storage'},
  lockedTargets: {'pro_deck'},
  common: {'mode': const EnumProp({'learn', 'review'})},
  events: {
    'deck_open': {'deck': EnumProp(kDeckIds), 'owned': const BoolProp()},
    ...TelemetryDictionary.flow('purchase',
        start: {'target': const EnumProp({'pro_deck'})}),
  },
);
```

```dart
// lib/main.dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory(); // nebo adaptér nad SharedPreferences
  unawaited(Telemetry.init(
    app: 'lexify',                       // id z apps.yaml ve StoreMetrics
    appVersion: kAppVersion,
    dictionary: appDictionary,
    store: FileTelemetryStore('${dir.path}/telemetry'),
    lang: () => currentLocaleId,         // jeden z appDictionary.languages
    tester: const bool.fromEnvironment('TESTER_UNLOCK'),
    hadDataBefore: () => hasSavedState,  // true → days_band = pre, není to nová instalace
    common: () => {'mode': currentMode}, // hodnoty vlastních společných vlastností
  ));
  runApp(App(navigatorObservers: [TelemetryNavigatorObserver(kScreenRoutes)]));
}
```

```dart
Telemetry.track('deck_open', {'deck': 'animals', 'owned': true});
Telemetry.screen('deck');               // hry ručně; appky s trasami přes observer
Telemetry.feature('search');            // feature_use poprvé v relaci + sada pro feature_snapshot
final f = Telemetry.flow('purchase', {'target': 'pro_deck'});
f.end('ok');                            // purchase_end {result: ok, secs}
Telemetry.activation();                 // první „povedlo se“, jednou za instalaci
Telemetry.errorShown('network');
Telemetry.lockedTap('pro_deck');
await Telemetry.setEnabled(false);
```

`app_open` (studený start) posílá klient sám po `init`. `session_pause`,
`app_open` po návratu z pozadí, `screen_leave` a `feature_snapshot` také.

Celá ukázka je v [`example/`](example/): appka, slovník, `docs/telemetry.md` a
testy, které má každá appka zkopírovat.

## API

Všechno je statické na `Telemetry`. Nic nevyhazuje výjimku (kromě assertu na
nesoulad se slovníkem v debug buildu) a před `init` je všechno no-op.

```dart
static Future<void> init({
  required String app,
  required String appVersion,
  required TelemetryDictionary dictionary,
  required TelemetryStore store,
  required String Function() lang,
  bool tester = false,
  FutureOr<bool> Function()? hadDataBefore,       // ptá se jen při prvním spuštění s měřením
  Map<String, Object> Function()? common,         // vlastní společné vlastnosti appky
  Map<String, Object> Function()? pauseProps,     // vlastní vlastnosti session_pause
  FutureOr<String?> Function()? campaign,         // kampaň z install referreru, jen první spuštění
  bool suspended = false,                         // začít utlumeně (dětský profil)
  TelemetrySink? sink,                            // testy: nahradí defaultSink
  DateTime Function()? clock,                     // testy
  DateTime? launchedAt,
  bool startTimer = true,                         // testy: false
  bool observeLifecycle = true,                   // testy: false
});

static bool get isConfigured;                     // build má sink → zobrazit vypínač
static bool get isEnabled;                        // stav vypínače (výchozí true)
static Future<void> setEnabled(bool on);          // off smaže frontu hned
static Future<void> setTesterDevice(bool on);     // skrytý přepínač „moje zařízení“
static void suspend([String reason = 'kids']);    // úplné utlumení (zásada 14)
static void resume([String? reason]);             // bez argumentu zruší všechny důvody
static bool get isSuspended;

static void track(String event, [Map<String, Object> props = const {}]);
static void screen(String name);
static void feature(String feature);
static void activation();
static void errorShown(String kind);
static void lockedTap(String target);
static TelemetryFlow flow(String name,
    [Map<String, Object> props = const {}, Map<String, Object> Function()? live]);
// TelemetryFlow: void end(String result, [Map<String, Object> props = const {}]); bool get ended;

static void appPaused();                          // ruční háčky (desktop, window_manager)
static void appResumed();
static Future<void> appQuitting();                // rozloučení + krátký pokus odeslat (1,5 s)
static Future<void> flush();

static TelemetrySink? defaultSink(String app);    // LogSink / CollectorSink / null
static const bool debugLog;                       // TELEMETRY_DEBUG

// testy
static List<TelemetryEvent> get debugQueue;
static String? get debugSessionId;
static String? get debugScreen;
static Future<void> debugIdle();                  // počkat na zápisy do úložiště
static void resetForTest();
```

Další veřejné typy: `TelemetryDictionary`, `TelemetryProp` (`IntProp`,
`BoolProp`, `EnumProp`, `CampaignProp`), `TelemetryBands`, `telemetryLocaleId`,
`TelemetryEvent`, `TelemetrySink`, `SinkResult`, `LogSink`, `CollectorSink`,
`CollectorProtocol`, `TelemetryStore`, `FileTelemetryStore`,
`MemoryTelemetryStore`, `TelemetryNavigatorObserver`, `TelemetryFlow`,
`kOl1nTelemetryVersion`.

## Relace, pásma a chování

- Relace začíná studeným startem, nebo návratem po víc než 30 minutách v
  pozadí (`app_open` se `start: resume`, nové ID relace, `screen_view` aktuální
  obrazovky s `prev: none`).
- `session_pause` jde hned při odchodu do pozadí (`hidden`, `paused`,
  `detached`) nebo zavření; `inactive` se ignoruje.
- `i` je pořadí události v relaci od 1; příjemce podle `(s, i)` odstraní
  duplicity.
- `session_band_first` / `days_band_first`: první relace instalace v daném
  pásmu. Dají přesné počty instalací, které došly k 2., 3., 6. a 11. relaci a ke
  dni 1, 2, 7 a 30, bez jakéhokoli ID.
- `day_first` / `week_first` / `month_first`: první `app_open` zařízení v
  místním kalendářním dni, v týdnu od pondělí a v měsíci. Počet `app_open`
  s příznakem za den, týden a měsíc je DAU, WAU a MAU, opět bez ID. Klient si
  pamatuje jen den posledního `app_open` (`telemetry_last_open_day`). Relace
  ve vypnutém nebo utlumeném stavu se nepočítá, takže první *odeslaný*
  `app_open` dne má `day_first: true`.
- `install_week` / `day_index` (od 0.3.0): jen v `app_open` s `day_first: true`.
  `install_week` je týden prvního spuštění s měřením (`TelemetryCalendar.week`,
  pondělí = `TelemetryCalendar.monday`), `day_index` počet dní od něj (strop
  400). Retence D*n* kohorty W = počet `app_open` s (W, n) / počet s (W, 0),
  bez ID. Chybí u `days_band: pre` (skutečný den instalace neznáme).
- `days_band: pre` a `first_session: false` pro toho, kdo appku používal před
  zavedením měření (`hadDataBefore`).
- `feature_snapshot` po `app_open` 3., 6. a 11. relace: `f_<funkce>` ano/ne
  (použito kdykoli předtím) a `features_used`.
- `screen_leave.actions` = události appky (ne jádra), volání `feature()` a
  `lockedTap()` během pobytu na obrazovce. Čas na obrazovce, `active_secs` a
  `secs` toků počítají jen popředí.
- **Parkovaná událost:** tok otevřený při odchodu do pozadí uloží svůj konec
  (`<x>_end` s `result: background`, `secs` do pauzy a vlastnostmi z `live`)
  do úložiště. Návrat ho zahodí a tok běží dál; když se proces už nevrátí,
  další spuštění ho pošle s původním časem a relací. `appQuitting()` ho
  pošle hned. Konec, který neprojde slovníkem (třeba chybí povinná vlastnost
  bez `live`), se neparkuje.
- `campaign` jde jen v prvním `app_open` nové instalace a jen ve tvaru
  `^[a-z0-9-]{1,24}$`; jinak se vynechá.

## Slovník

`TelemetryDictionary(...)` = jádro + appka. Typy hodnot jsou jen čtyři:

| Typ | Hodnota |
|---|---|
| `IntProp([max = 1000000000])` | celé číslo `0..max`; `IntProp.optional` smí chybět |
| `BoolProp()` | ano/ne |
| `EnumProp({...})` | jedna hodnota z uzavřeného seznamu, `^[A-Za-z0-9_.+-]{1,40}$` |
| `CampaignProp()` | jen `app_open.campaign` v jádru |

Parametry: `appVersion`, `languages` (povinné), `screens`, `features`,
`errorKinds`, `lockedTargets`, `common` (vlastní společné vlastnosti),
`sessionPause` (vlastní vlastnosti `session_pause`), `events` (události
appky). Appka nesmí předefinovat jméno z jádra (`ArgumentError`).
`TelemetryDictionary.flow(name, {results, start, end})` vrátí dvojici
`<name>_start` / `<name>_end`; `result` vždy obsahuje `ok`, `cancel`, `error`,
`background`, a `secs`.

Jádro (§6.1, §6.2 plánu):

| Událost | Vlastnosti | Kdy existuje |
|---|---|---|
| `app_open` | `start` (`cold`/`resume`), `session_band_first`, `days_band_first`, `day_first`, `week_first`, `month_first`, `install_week` a `day_index` (jen s `day_first`), `campaign` (volitelně) | vždy |
| `screen_view` | `screen`, `prev` | vždy |
| `screen_leave` | `screen`, `secs`, `actions` | vždy |
| `session_pause` | `active_secs`, `screen`, `screen_secs` + `sessionPause` | vždy |
| `activation` | `secs` (od `app_open` relace) | vždy |
| `feature_use` | `feature` | s `features` |
| `feature_snapshot` | `f_<funkce>`…, `features_used` | s `features` |
| `error_shown` | `kind`, `screen` | s `errorKinds` |
| `locked_tap` | `target` | s `lockedTargets` |

Společné vlastnosti jádra: `app_version`, `platform` (`ios`, `android`,
`macos`, `windows`, `linux`, `other`), `lang`, `session_band`, `days_band`,
`first_session`, `tester`. K obrazovkám appky se vždy přidá `other`; `prev`,
`session_pause.screen` a `error_shown.screen` mají navíc `none`.

Pravidla pro události appky (plán §6.3): snake_case `objekt_sloveso`; tok je
`<x>_start` / `<x>_end`; do začátku nejvýš 15 událostí nad jádro; slovník se
mění nejvýš jednou na vydání a každá změna je změna politiky soukromí.

### LiveOps (od 0.2.0)

Sdílený slovník pro balíček `ol1n_liveops` (plán LIVEOPS §6.2: dropy,
lokální notifikace, žádost o hodnocení, hlavní akce appky). Není to jádro:
appka ho zapne rozprostřením do `events:` a v `docs/telemetry.md` ho vypíše
jako jakékoli jiné události. `ol1n_liveops` sám nic neposílá, volá
`Telemetry.track`.

```dart
final appDictionary = TelemetryDictionary(
  // ...
  common: {'tier': TelemetryLiveOps.tierProp},     // free | pack | pass
  events: {
    ...TelemetryDictionary.liveOps(
      coreActions: {'photo_saved'},
      moments: {'photo_saved'},                    // happyMoment(...)
      drops: {'carnival_2027'},                    // id dropů jako výčet
      notifications: true,
    ),
  },
);
```

| Událost | Vlastnosti | Kdy existuje |
|---|---|---|
| `core_action` | `action` (výčet `coreActions`) | vždy |
| `paywall_view` | — | vždy |
| `store_review_link` | — (klepnutí na „Ohodnotit“ v Nastavení) | vždy |
| `review_requested` | `moment` | s `moments` |
| `drop_seen` | `drop` | s `drops` |
| `drop_open` | `drop`, `via` (`apple_event`, `cpp`, `play_promo`, `notif`, `card`, `web`) | s `drops` |
| `notif_optin` | `result` (`granted`, `denied`) | s `notifications` |
| `notif_open` | `drop` | s `drops` a `notifications` |

Nákupní cestu dál měří tok `purchase_start` / `purchase_end`
(`TelemetryDictionary.flow('purchase', ...)`) a `locked_tap`.

### `docs/telemetry.md` v appce

Stejný formát jako Kirian (`Kiran/docs/telemetry.md`). Test čte jen tohle:

- sekce `## Common properties` (nebo `## Společné vlastnosti`): řádky tabulky,
  jejichž první buňka je `` `jméno` ``, jsou přesně `dictionary.common`;
- sekce `## Events` (nebo `## Události`): každý nadpis ``### `událost` `` je
  jedna událost a řádky tabulky pod ním jsou přesně její vlastnosti; sekce
  končí dalším nadpisem `##`;
- zbytek dokumentu (úvod, pravidla, aktivace, seznam funkcí, čtení dat) je
  volný.

Jádro se v dokumentu vypisuje také. Kostru vygeneruje
`telemetryDocSkeleton(appDictionary)` (vypsat jednou v testu a vložit), vzor
je [`example/docs/telemetry.md`](example/docs/telemetry.md).

```markdown
## Common properties

| Property | Type | Values |
|---|---|---|
| `app_version` | enum | the app version |
...

## Events

### `app_open`

Cold start, or a new session after more than 30 minutes in the background.

| Property | Type | Values |
|---|---|---|
| `start` | enum | `cold`, `resume` |
...
```

## Obrazovky

`TelemetryNavigatorObserver(Map<String, String> routes, {bool pageRoutesOnly = true})`
mapuje **názvy** tras (`RouteSettings.name`) na výčet obrazovek. Klíč smí mít
segmenty `:param` (`'/story/:id': 'story'`), query string se ignoruje,
nepojmenovaná nebo neznámá trasa je `other`. Dialogy a sheety obrazovku
nemění. Cesta s hodnotami (`/story/123`) nikdy neopustí zařízení.

```dart
MaterialApp(navigatorObservers: [TelemetryNavigatorObserver(kScreenRoutes)]);
GoRouter(observers: [TelemetryNavigatorObserver(kScreenRoutes)], routes: ...);
```

U go_routeru je `RouteSettings.name` jméno trasy (`GoRoute(name: ...)`), pokud
ho trasa má; jinak ověř v testu, co observer dostává, a mapu podle toho
nastav. Hry hlásí stavy ručně: `Telemetry.screen('play')`.

## Životní cyklus a desktop

Na mobilu nic: klient sám poslouchá `WidgetsBinding`. Na desktopu s
`window_manager` (minimalizace, zavírání okna) ruční háčky; opakované volání
nevadí:

```dart
class _Win with WindowListener {
  @override void onWindowMinimize() => Telemetry.appPaused();
  @override void onWindowRestore() => Telemetry.appResumed();
  @override void onWindowClose() async {
    await Telemetry.appQuitting();
    await windowManager.destroy();
  }
}
```

Vlastní „Ukončit“ v menu hry: ukonči otevřené toky (`f.end('quit')`), pak
`await Telemetry.appQuitting()`.

## Dětský režim (zásada 14)

Dětská appka `Telemetry.init` vůbec nevolá. Dětský profil v jinak měřené
appce: `Telemetry.suspend('kids')` při vstupu, `Telemetry.resume('kids')` při
odchodu, nebo `init(suspended: true)`, když appka startuje v dětském profilu.
Během utlumení se nic nezaznamená ani neodešle (ani dřívější fronta);
aktuální obrazovka a otevřené toky se zapomenou. Relace, která začala
utlumeně, dostane `app_open` až při `resume`. Lokální počitadlo relací běží
dál (nic z něj neodchází).

## Vypínač v nastavení

```dart
if (Telemetry.isConfigured)
  SwitchListTile(
    title: Text(l10n.statsToggle),     // texty ve všech ARB jazycích appky
    value: Telemetry.isEnabled,
    onChanged: (on) async { await Telemetry.setEnabled(on); setState(() {}); },
  ),
```

`isConfigured` je false bez klíče (vypínač se nezobrazuje) a vždy na webu.

## Úložiště

Klient si drží pár hodnot: vypínač, den instalace, počet relací, poslední
pásmo dnů, použité funkce, příznak aktivace, testerské zařízení, frontu a
parkované konce. Klíče začínají `telemetry_`, hodnoty jsou řetězce. Rozhraní:

```dart
abstract interface class TelemetryStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}
```

V balíčku: `FileTelemetryStore(String directory)` (soubor na klíč, atomický
zápis, adresář dá appka; na webu prázdný) a `MemoryTelemetryStore` (testy).
Adaptér si appka napíše sama, aby balíček nenesl cizí závislost:

```dart
// SharedPreferences
class PrefsTelemetryStore implements TelemetryStore {
  PrefsTelemetryStore(this._prefs);
  final SharedPreferences _prefs;
  @override
  Future<String?> read(String key) async => _prefs.getString(key);
  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
  @override
  Future<void> remove(String key) => _prefs.remove(key);
}

store: PrefsTelemetryStore(await SharedPreferences.getInstance()),
```

```dart
// SharedPreferencesAsync (nové API)
class AsyncPrefsTelemetryStore implements TelemetryStore {
  final _prefs = SharedPreferencesAsync();
  @override
  Future<String?> read(String key) => _prefs.getString(key);
  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);
  @override
  Future<void> remove(String key) => _prefs.remove(key);
}
```

```dart
// Hive
class HiveTelemetryStore implements TelemetryStore {
  HiveTelemetryStore(this._box); // await Hive.openBox<String>('telemetry')
  final Box<String> _box;
  @override
  Future<String?> read(String key) async => _box.get(key);
  @override
  Future<void> write(String key, String value) => _box.put(key, value);
  @override
  Future<void> remove(String key) => _box.delete(key);
}
```

`FileTelemetryStore` chce adresář; bez `path_provider` použij adaptér nad
tím, co appka už má. Pozor: `hadDataBefore` nesmí číst klíče `telemetry_*`.

## Build a tajemství

| `--dart-define` | Význam |
|---|---|
| `TELEMETRY_KEY` | klíč appky u příjemce; prázdný → nic se neposílá |
| `TELEMETRY_HOST` | adresa příjemce, musí být `https`; prázdná → nic se neposílá |
| `TELEMETRY_DEBUG` | `true` → události se vypisují do konzole (`LogSink`) místo odesílání |

Release workflow předávají obojí z GitHub secrets stejných jmen:

```yaml
flutter build ipa --release --dart-define=TELEMETRY_KEY=${{ secrets.TELEMETRY_KEY }} --dart-define=TELEMETRY_HOST=${{ secrets.TELEMETRY_HOST }}
```

Nenastavené tajemství se rozbalí na prázdný řetězec a build je tichý. Klíč ani
adresa příjemce nepatří do repa. Měření potřebuje síť: ověř `INTERNET` v
release `AndroidManifest.xml` a `com.apple.security.network.client` na macOS;
pokud je appka dosud neměla, napiš to do PR (zásada 15).

Ruční kontrola bez klíče:

```bash
flutter run --dart-define=TELEMETRY_DEBUG=true
```

## Testovací sada

`package:ol1n_telemetry/testing.dart` (jen pro testy, používá `dart:io`).
Každá kontrola vrací seznam problémů, prázdný = v pořádku:

| Funkce | Hlídá |
|---|---|
| `telemetryDocProblems(dictionary, markdown)` | slovník = `docs/telemetry.md` |
| `telemetryDictionaryProblems(dictionary)` | žádná vlastnost není volný text; jména a limity protokolu v1 |
| `telemetryVersionProblems(kAppVersion, pubspecYaml)` | konstanta verze = `version:` v `pubspec.yaml` (bez build čísla) |
| `telemetryNoKeyProblems(dictionary, {common, pauseProps})` | bez klíče žádné síťové volání ani přístup k úložišti |
| `telemetryOffProblems(dictionary, {common, pauseProps})` | vypnuto = fronta smazaná, nic se neposílá, vypnuto i po restartu |
| `telemetryTrackCallProblems(dictionary, {libDir = 'lib'})` | `Telemetry.track('…'` / `Telemetry.flow('…'` s doslovným jménem, jen události ze slovníku, každá událost appky se někde posílá |

Pomocníci: `FakeSink` (`batches`, `sent`, `result`), `MemoryTelemetryStore`
(`values`, `operations`), `telemetryDocSkeleton(dictionary)`,
`telemetrySampleProps(dictionary, event)`.

Test, který zkopíruje každá appka (`test/telemetry_test.dart`):

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/testing.dart';
import 'package:my_app/telemetry/telemetry_dictionary.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('docs/telemetry.md lists exactly the dictionary', () {
    expect(telemetryDocProblems(appDictionary, File('docs/telemetry.md').readAsStringSync()), isEmpty);
  });
  test('no property is free text', () {
    expect(telemetryDictionaryProblems(appDictionary), isEmpty);
  });
  test('app version matches pubspec.yaml', () {
    expect(telemetryVersionProblems(kAppVersion, File('pubspec.yaml').readAsStringSync()), isEmpty);
  });
  test('the code sends only dictionary events, and every one of them', () {
    expect(telemetryTrackCallProblems(appDictionary), isEmpty);
  });
  test('no key, no network', () async {
    expect(await telemetryNoKeyProblems(appDictionary), isEmpty);
  });
  test('off means nothing', () async {
    expect(await telemetryOffProblems(appDictionary), isEmpty);
  });
}
```

Cesty jsou relativní k adresáři, kde běží `flutter test` (kořen balíčku
appky). Leží-li `docs/` o úroveň výš (Kirian: `tyrian_mobile/` vedle `docs/`),
použij `../docs/telemetry.md`. Vlastní testy háčků appky: `Telemetry.init(...,
sink: FakeSink(), store: MemoryTelemetryStore(), clock: () => t, startTimer:
false, observeLifecycle: false)` a `Telemetry.debugQueue`; v `tearDown`
`Telemetry.resetForTest()`.

## Protokol

`POST {TELEMETRY_HOST}/v1/batch`, hlavička `X-Telemetry-Key`, tělo
`{"v":1,"app":"…","events":[{"n","t","s","i","p"}]}`. Odpovědi: `2xx` přijato;
`408`, `429`, `5xx` zkusit později; ostatní (`400`, `401`, `413`, …) dávku
zahodit. Specifikace je v [`docs/protocol.md`](docs/protocol.md), ukázkové
dávky a očekávané výsledky v [`testdata/`](testdata/) (`cases.json`); příjemce
je kopíruje do svých testů.

## Přechod z Kirianu

| Kirian (`TelemetryService`) | `ol1n_telemetry` |
|---|---|
| `TelemetryService.instance.init(...)`, `context` | `Telemetry.init(..., common:, lang:, tester:)` |
| `SharedPreferences` | `TelemetryStore` (adaptér `PrefsTelemetryStore`, viz výše); klíče jsou stejné (`telemetry_*`) |
| `_legacyKeys` | `hadDataBefore: () => legacyKeys.any(prefs.containsKey)` |
| `TelemetryDictionary.common/events` (statické) | instance `TelemetryDictionary(...)`; `line`, `skin`, `input`, `mode`, `difficulty` do `common:` |
| `appPaused(screen:, index:)` | `Telemetry.appPaused()`; `screen` z `Telemetry.screen()`, `index`, `sectors`, `deaths` přes `sessionPause:` + `pauseProps:` |
| `sectorStarted` / `sectorEnded` + `telemetry_pending` | `Telemetry.flow('sector', props, live)` / `end(result, props)`; parkování je obecné |
| `PostHogSink` | `CollectorSink` (protokol v1), vybírá `defaultSink` |
| `menu_ready`, ComCenter, `input` | zůstávají v Kirianu jako události a společné vlastnosti appky |
| nově | `i`, `session_band_first`, `days_band_first`, `activation`, `feature_*`, `screen_*`, `error_shown`, `locked_tap`, `campaign` |

## Vývoj

```bash
flutter pub get && (cd example && flutter pub get)
flutter analyze
flutter test
cd example && flutter test && flutter test --dart-define=TELEMETRY_DEBUG=true test/session_test.dart
```

Poslední příkaz vypíše celou relaci ukázkové appky. Spuštění ukázky v okně:
`cd example && flutter create --platforms=macos . && flutter run -d macos
--dart-define=TELEMETRY_DEBUG=true`.

Vydání: verze v `pubspec.yaml` a `kOl1nTelemetryVersion` (test hlídá shodu),
`CHANGELOG.md`, tag `vX.Y.Z`. API se zmrazí jako `v1.0.0` po pilotech
(MirrorBooth, Puff).

## Licence

MIT, viz [LICENSE](LICENSE).
