# Anonymous usage statistics

The example app sends a small set of anonymous events through
`ol1n_telemetry`. This file is the **event dictionary**: the constant
`exampleDictionary` (`lib/telemetry_dictionary.dart`) and this document list
exactly the same events and properties, and `test/telemetry_test.dart` fails
when they drift apart.

Adding an event or a property is a change to the privacy policy. Ask the
owner first.

## Rules

The rules of `ol1n_telemetry` apply unchanged: no persistent identifier,
cohorts computed on the device, only enums, bands and numbers, no key → no
network, off wipes the queue at once. See the package README.

## Activation

The first rated card (`card_rate`).

## Features

`search`, `shuffle`.

## Common properties

Sent with every event.

| Property | Type | Values |
|---|---|---|
| `app_version` | enum | the app version (`kAppVersion`, checked against `pubspec.yaml`) |
| `platform` | enum | `ios`, `android`, `macos`, `windows`, `linux`, `other` |
| `lang` | enum | the app's language: `en`, `cs` |
| `session_band` | band | session number: `1`, `2`, `3-5`, `6-10`, `11+` |
| `days_band` | band | days since measuring began: `0`, `1`, `2-6`, `7-29`, `30+`, `pre` |
| `first_session` | bool | the very first session of a new install |
| `tester` | bool | tester build or tester device |
| `theme` | enum | `light`, `dark` |

## Events

### `app_open`

Cold start, or a new session after more than 30 minutes in the background.

| Property | Type | Values |
|---|---|---|
| `start` | enum | `cold`, `resume` |
| `session_band_first` | bool | the first session of this install in its `session_band` |
| `days_band_first` | bool | the first session of this install in its `days_band` |
| `day_first` | bool | the first `app_open` on this device in its local calendar day (DAU) |
| `week_first` | bool | the first `app_open` on this device in its Monday-based week (WAU) |
| `month_first` | bool | the first `app_open` on this device in its calendar month (MAU) |
| `install_week` | int | optional, only with `day_first: true`; the Monday-based week of the first measured launch |
| `day_index` | int | optional, only with `day_first: true`; days since the first measured launch, capped at 400 |
| `campaign` | campaign | optional; QR campaign of a new install, `^[a-z0-9-]{1,24}$` |

### `screen_view`

A screen appeared.

| Property | Type | Values |
|---|---|---|
| `screen` | enum | `home`, `cards`, `card`, `settings`, `other` |
| `prev` | enum | the previous screen, or `none` |

### `screen_leave`

A screen was left.

| Property | Type | Values |
|---|---|---|
| `screen` | enum | as in `screen_view` |
| `secs` | int | foreground seconds on the screen |
| `actions` | int | app events, feature uses and locked taps during the stay |

### `session_pause`

The app went to the background or is closing. Sent at once.

| Property | Type | Values |
|---|---|---|
| `active_secs` | int | foreground seconds in this session |
| `screen` | enum | the screen at the time, or `none` |
| `screen_secs` | int | foreground seconds on that screen |

### `activation`

The first rated card on this install. Once per install.

| Property | Type | Values |
|---|---|---|
| `secs` | int | seconds since this session's `app_open` |

### `feature_use`

The first use of a feature in a session.

| Property | Type | Values |
|---|---|---|
| `feature` | enum | `search`, `shuffle` |

### `feature_snapshot`

After `app_open` of the 3rd, 6th and 11th session: which features this
install has ever used.

| Property | Type | Values |
|---|---|---|
| `f_search` | bool | search used |
| `f_shuffle` | bool | shuffle used |
| `features_used` | int | how many of them |

### `error_shown`

The user saw an error.

| Property | Type | Values |
|---|---|---|
| `kind` | enum | `load` |
| `screen` | enum | the screen at the time, or `none` |

### `locked_tap`

A tap on something locked.

| Property | Type | Values |
|---|---|---|
| `target` | enum | `pro_pack` |

### `card_rate`

A card was rated.

| Property | Type | Values |
|---|---|---|
| `grade` | enum | `again`, `good`, `easy` |

### `export_start`

An export began.

| Property | Type | Values |
|---|---|---|

### `export_end`

The export ended.

| Property | Type | Values |
|---|---|---|
| `result` | enum | `ok`, `cancel`, `error`, `background` |
| `secs` | int | foreground seconds |
| `cards` | int | cards exported |
