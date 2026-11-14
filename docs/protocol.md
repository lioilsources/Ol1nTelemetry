# Protokol měření v1

Specifikace rozhraní mezi klientem `ol1n_telemetry` a příjemcem
(`cmd/telemetry-ingest` ve StoreMetrics). Zdroj: plán
`DevConventions/Prompts/04-PLAN-analytika.md` §5.1. Ukázkové dávky a
očekávané výsledky jsou v [`../testdata/`](../testdata/); příjemce je kopíruje
do svých testů, balíček je ověřuje referenčním validátorem
(`test/protocol_test.dart`).

## Požadavek

```
POST {TELEMETRY_HOST}/v1/batch
Content-Type: application/json
X-Telemetry-Key: <klíč appky>
```

- `TELEMETRY_HOST` je `https://…`; případná cesta v adrese se zachová
  (`https://h/x` → `https://h/x/v1/batch`).
- Klíč odděluje appky a jde zneplatnit; není silné tajemství (je v binárce).
- Klient posílá `User-Agent: ol1n_telemetry/<verze>`. Nic dalšího o zařízení.

## Tělo

```json
{"v":1,"app":"lexify","events":[
  {"n":"app_open","t":"2026-11-14T10:00:00.000Z","s":"3f2a9c0e5b7d41e8a6c2f09b1d4e7a53","i":1,
   "p":{"start":"cold","session_band_first":true,"days_band_first":true,
        "app_version":"2.3.4","platform":"ios","lang":"cs",
        "session_band":"1","days_band":"0","first_session":true,"tester":false}}
]}
```

### Obálka

| Pole | Povinné | Pravidlo |
|---|---|---|
| `v` | ano | `1` |
| `app` | ano | `^[a-z][a-z0-9-]{1,31}$`, id z `apps.yaml` ve StoreMetrics; musí odpovídat klíči |
| `events` | ano | pole, 1 až 100 událostí |

Neznámá pole obálky i události příjemce ignoruje (dopředná kompatibilita).

### Událost

| Pole | Povinné | Pravidlo |
|---|---|---|
| `n` | ano | název `^[a-z][a-z0-9_]{1,39}$` |
| `t` | ano | čas vzniku, ISO 8601 v UTC (`…Z`) |
| `s` | ano | ID relace, `^[0-9a-f]{32}$` (128 bitů, náhodné, jen v paměti klienta) |
| `i` | ne | pořadí v relaci, celé číslo od 1 |
| `p` | ano | objekt vlastností, nejvýš 32 |

Vlastnost: jméno `^[a-z][a-z0-9_]{1,39}$`, hodnota je právě jedno z

- `true` / `false`,
- celé číslo `0` až `1000000000` (ne zlomek, ne záporné),
- řetězec `^[A-Za-z0-9_.+-]{1,40}$`.

Cokoli jiného (objekt, pole, `null`, mezera, diakritika, delší řetězec) je
neplatná událost.

## Zpracování

- **Obálka** neplatná (špatné `v`, `app`, `events` není pole, je prázdné nebo
  má víc než 100 položek) → `400`, nic se neuloží.
- **Událost** neplatná → zahodí se jen ona, ostatní se uloží; počítá se do
  `ingest_stats` podle důvodu. Chyba v appce stojí událost, ne únik.
- **Duplicity:** událost s `i` a dvojicí `(app, s, i)`, která už je uložená
  (i v téže dávce), se přeskočí. Událost bez `i` se přijme bez kontroly
  duplicit.
- **Čas:** `t` víc než 10 minut v budoucnosti se nahradí časem příjmu; `t`
  starší než 30 dní se zahodí (neplatná událost).
- **Kampaň:** `p.campaign` (jen u `app_open`) se ověří proti `qr_placements`;
  neznámá hodnota se uloží jako `other`.
- **Země** z hlavičky `CF-IPCountry`, pokud to appka má povolené. IP adresa
  (`CF-Connecting-IP`, `X-Forwarded-For`, spojení) se nikam nezapisuje.

## Odpovědi

| Kód | Kdy | Klient |
|---|---|---|
| `204` | dávka přijata (i když v ní byly neplatné nebo duplicitní události) | smaže z fronty |
| `400` | neplatná obálka, nečitelný JSON | zahodí dávku |
| `401` | chybějící, neznámý nebo zneplatněný klíč, nebo klíč jiné appky | zahodí dávku |
| `413` | tělo nad 64 kB | zahodí dávku |
| `408` | timeout | zkusí později |
| `429` | omezení četnosti, denní strop klíče | zkusí později |
| `5xx` | chyba příjemce | zkusí později |

Klient: každý jiný `2xx` je přijato; každý jiný kód je zahodit; síťová chyba
nebo timeout je zkusit později (`CollectorProtocol.resultFor`,
`SinkResult`). Tělo odpovědi klient nečte.

## Klient

- Dávky po 50 událostech, nejvýš 4 dávky za jedno odeslání; odesílá se na 30s
  časovači a hned po `session_pause`.
- Dávku nad 100 událostí nebo 64 kB `CollectorSink` rozdělí. Když se kterákoli
  část má zkusit znovu, zkusí se znovu celá dávka; už uložené části příjemce
  přeskočí podle `(s, i)`.
- Timeouty: spojení 5 s, požadavek 8 s, celé odeslání 12 s; při zavírání appky
  1,5 s.
- Bez `TELEMETRY_KEY` a `https` `TELEMETRY_HOST` se nevytvoří žádný sink a
  klient neudělá jediné síťové volání.

## Testovací data

`testdata/cases.json` uvádí pro každý soubor očekávaný kód a pro `204` počty
`stored`, `rejected` a `duplicates` (u `mixed_events.json` i důvod každé
odmítnuté události v pořadí):

| Soubor | Výsledek |
|---|---|
| `valid.json` | `204`, 5 uloženo |
| `bad_version.json` | `400` (`v: 2`) |
| `bad_app.json` | `400` (`app` s velkými písmeny a mezerou) |
| `missing_app.json` | `400` |
| `events_not_list.json` | `400` |
| `empty_events.json` | `400` |
| `too_many_events.json` | `400` (101 událostí) |
| `mixed_events.json` | `204`, 2 uloženy (jedna bez `i`), 17 odmítnuto |
| `duplicates.json` | `204`, 2 uloženy, 1 duplicita |

Pravidla času závisí na hodinách příjemce, proto pro ně statický soubor není;
příjemce je testuje s pevně nastaveným časem.

## Změny protokolu

Nová verze je nové `v` a nová cesta (`/v2/batch`); příjemce drží `v1`, dokud
ho posílá kterákoli vydaná verze appky. Změny se zapisují sem, do
`CHANGELOG.md` a do `shared/infra.md`.
