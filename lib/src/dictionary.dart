import 'dart:ui' show Locale;

/// Version of this package. Kept in step with `pubspec.yaml` by a test.
const kOl1nTelemetryVersion = '0.3.1';

/// The largest whole number a property may carry (protocol v1).
const kTelemetryMaxInt = 1000000000;

/// Event names (protocol v1).
final kTelemetryEventName = RegExp(r'^[a-z][a-z0-9_]{1,39}$');

/// Property names. Same shape as event names.
final kTelemetryPropName = RegExp(r'^[a-z][a-z0-9_]{1,39}$');

/// Every string value that leaves the device (protocol v1).
final kTelemetryToken = RegExp(r'^[A-Za-z0-9_.+-]{1,40}$');

/// The only value that comes from outside the app (install referrer, §6.4).
final kTelemetryCampaign = RegExp(r'^[a-z0-9-]{1,24}$');

/// `app_open.day_index` stops here: day 400 and later all read 400.
const kTelemetryMaxDayIndex = 400;

/// Largest `app_open.install_week` ([TelemetryCalendar.week]; year ~2160).
const kTelemetryMaxWeek = 10000;

/// At most this many properties per event, common ones included.
const kTelemetryMaxProps = 32;

/// The kind of value a property may carry. There are exactly four, and none
/// of them is free text.
sealed class TelemetryProp {
  const TelemetryProp();

  bool accepts(Object? value);

  /// A property that may be left out ([CampaignProp], [IntProp.optional]).
  bool get optional => false;

  /// The type column in `docs/telemetry.md`.
  String get docType;
}

/// A whole number in `0..max`.
final class IntProp extends TelemetryProp {
  final int max;
  const IntProp([this.max = kTelemetryMaxInt]) : optional = false;

  /// May be left out of the event (the cohort of the core `app_open`).
  const IntProp.optional([this.max = kTelemetryMaxInt]) : optional = true;

  @override
  final bool optional;

  @override
  bool accepts(Object? value) => value is int && value >= 0 && value <= max;

  @override
  String get docType => 'int';
}

/// Yes or no.
final class BoolProp extends TelemetryProp {
  const BoolProp();

  @override
  bool accepts(Object? value) => value is bool;

  @override
  String get docType => 'bool';
}

/// One value out of a closed list. Catalogue names (levels, packs, skins,
/// languages) are enums too.
final class EnumProp extends TelemetryProp {
  final Set<String> values;
  const EnumProp(this.values);

  @override
  bool accepts(Object? value) => value is String && values.contains(value);

  @override
  String get docType => 'enum';
}

/// The QR campaign from the install referrer (plan §6.4): optional, and only
/// in the shape [kTelemetryCampaign]. The collector checks it against the
/// known placements. Used by the core `app_open`; apps do not need it.
final class CampaignProp extends TelemetryProp {
  const CampaignProp();

  @override
  bool accepts(Object? value) =>
      value is String && kTelemetryCampaign.hasMatch(value);

  @override
  bool get optional => true;

  @override
  String get docType => 'campaign';
}

/// The app's language as it goes out: `en`, `pt_PT`, `zh_Hant`.
String telemetryLocaleId(Locale locale) => locale.toString();

/// Cohort bands (plan §4.2). Pure functions so tests can pin every edge.
abstract final class TelemetryBands {
  static const sessions = ['1', '2', '3-5', '6-10', '11+'];
  static const days = ['0', '1', '2-6', '7-29', '30+', 'pre'];

  static String session(int n) => n <= 1
      ? '1'
      : n == 2
          ? '2'
          : n <= 5
              ? '3-5'
              : n <= 10
                  ? '6-10'
                  : '11+';

  /// Days since measuring began on this device; `pre` for someone who used
  /// the app before measuring began (their real install day is unknown).
  static String daysSince(int d, {bool legacy = false}) => legacy
      ? 'pre'
      : d <= 0
          ? '0'
          : d == 1
              ? '1'
              : d <= 6
                  ? '2-6'
                  : d <= 29
                      ? '7-29'
                      : '30+';
}

/// Calendar ids for the `day_first` / `week_first` / `month_first` flags of
/// `app_open`. A day is the device's local calendar day counted from
/// 1970-01-01; weeks start on Monday (ISO). Pure, so tests pin every edge.
abstract final class TelemetryCalendar {
  /// Local calendar day of [t], as days since 1970-01-01.
  static int day(DateTime t) =>
      DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// Monday-based week of a [day]. 1970-01-01 was a Thursday, so day 4
  /// (Monday 1970-01-05) starts week 1.
  static int week(int day) => (day + 3) ~/ 7;

  /// The Monday that starts [week], as a UTC date. Inverse of [week].
  static DateTime monday(int week) => DateTime.fromMillisecondsSinceEpoch(
      (week * 7 - 3) * Duration.millisecondsPerDay,
      isUtc: true);

  /// Month of a [day], as `year * 12 + month - 1`.
  static int month(int day) {
    final d = DateTime.fromMillisecondsSinceEpoch(
        day * Duration.millisecondsPerDay,
        isUtc: true);
    return d.year * 12 + d.month - 1;
  }
}

/// The shared LiveOps vocabulary (LIVEOPS plan §6.2), sent by
/// `ol1n_liveops`: drops, local notifications, review prompt and the main
/// action of the app. Not core: an app opts in by spreading
/// [TelemetryDictionary.liveOps] into `events:`, and lists the events in its
/// `docs/telemetry.md` like any other.
abstract final class TelemetryLiveOps {
  /// How a drop was opened.
  static const via = {'apple_event', 'cpp', 'play_promo', 'notif', 'card', 'web'};

  /// What the user holds; a common property the app adds with [tierProp].
  static const tiers = {'free', 'pack', 'pass'};

  /// `common: {'tier': TelemetryLiveOps.tierProp}`.
  static const tierProp = EnumProp(tiers);

  /// Result of the notification permission request.
  static const optinResults = {'granted', 'denied'};

  /// Events of [TelemetryDictionary.liveOps] that the `ol1n_liveops` package
  /// sends through the app's `meter`, not the app's own code. The track-call
  /// check of the testing kit does not expect them in `lib/`.
  static const packageEvents = {
    'core_action',
    'paywall_view',
    'review_requested',
    'store_review_link',
    'drop_seen',
    'drop_open',
    'notif_optin',
    'notif_open',
  };
}

/// One app's event dictionary: the shared core (plan §6.1, §6.2) plus the
/// app's own common properties and events. Everything the client sends is
/// validated against it; whatever does not match is dropped (and asserts in
/// debug builds). `docs/telemetry.md` of the app lists exactly the same, and
/// `package:ol1n_telemetry/testing.dart` checks that.
class TelemetryDictionary {
  /// Core common properties, sent with every event.
  static const coreCommon = [
    'app_version',
    'platform',
    'lang',
    'session_band',
    'days_band',
    'first_session',
    'tester',
  ];

  /// Core events. `feature_use` and `feature_snapshot` exist only when the
  /// app names [features]; `error_shown` only with [errorKinds];
  /// `locked_tap` only with [lockedTargets].
  static const coreEvents = [
    'app_open',
    'screen_view',
    'screen_leave',
    'session_pause',
    'activation',
    'feature_use',
    'feature_snapshot',
    'error_shown',
    'locked_tap',
  ];

  static const platforms = {
    'ios',
    'android',
    'macos',
    'windows',
    'linux',
    'other',
  };

  /// Default results of a flow end (plan §6.3); `background` is what a flow
  /// left open in the background reports if the app never comes back.
  static const flowResults = {'ok', 'cancel', 'error', 'background'};

  static const _secs = IntProp(86400);
  static const _count = IntProp(100000);

  final String appVersion;
  final Set<String> languages;

  /// Screens as the app reports them. `other` (an unmapped route) is always
  /// added; `none` (no screen yet) is added where a screen may be absent.
  final Set<String> screens;
  final Set<String> features;
  final Set<String> errorKinds;
  final Set<String> lockedTargets;

  /// Core and app common properties.
  final Map<String, TelemetryProp> common;

  /// Core and app events, name → own properties (on top of [common]).
  final Map<String, Map<String, TelemetryProp>> events;

  /// The app's own events (not the core).
  final Set<String> appEvents;

  /// Extra properties the app adds to `session_pause` (filled by
  /// `pauseProps` in `Telemetry.init`).
  final Map<String, TelemetryProp> sessionPause;

  TelemetryDictionary._(
    this.appVersion,
    this.languages,
    this.screens,
    this.features,
    this.errorKinds,
    this.lockedTargets,
    this.common,
    this.events,
    this.appEvents,
    this.sessionPause,
  );

  /// Build an app's dictionary. Throws [ArgumentError] if the app redefines
  /// a core name.
  factory TelemetryDictionary({
    required String appVersion,
    required Set<String> languages,
    Set<String> screens = const {},
    Set<String> features = const {},
    Set<String> errorKinds = const {},
    Set<String> lockedTargets = const {},
    Map<String, TelemetryProp> common = const {},
    Map<String, TelemetryProp> sessionPause = const {},
    Map<String, Map<String, TelemetryProp>> events = const {},
  }) {
    final scr = {...screens, 'other'};
    final scrOrNone = {...scr, 'none'};
    final allCommon = <String, TelemetryProp>{
      'app_version': EnumProp({appVersion}),
      'platform': const EnumProp(platforms),
      'lang': EnumProp(languages),
      'session_band': EnumProp(TelemetryBands.sessions.toSet()),
      'days_band': EnumProp(TelemetryBands.days.toSet()),
      'first_session': const BoolProp(),
      'tester': const BoolProp(),
    };
    for (final k in common.keys) {
      if (allCommon.containsKey(k)) {
        throw ArgumentError.value(k, 'common', 'is a core common property');
      }
    }
    allCommon.addAll(common);

    final pause = <String, TelemetryProp>{
      'active_secs': _secs,
      'screen': EnumProp(scrOrNone),
      'screen_secs': _secs,
    };
    for (final k in sessionPause.keys) {
      if (pause.containsKey(k) || allCommon.containsKey(k)) {
        throw ArgumentError.value(k, 'sessionPause', 'is a core property');
      }
    }
    pause.addAll(sessionPause);

    final core = <String, Map<String, TelemetryProp>>{
      'app_open': {
        'start': const EnumProp({'cold', 'resume'}),
        'session_band_first': const BoolProp(),
        'days_band_first': const BoolProp(),
        'day_first': const BoolProp(),
        'week_first': const BoolProp(),
        'month_first': const BoolProp(),
        'install_week': const IntProp.optional(kTelemetryMaxWeek),
        'day_index': const IntProp.optional(kTelemetryMaxDayIndex),
        'campaign': const CampaignProp(),
      },
      'screen_view': {
        'screen': EnumProp(scr),
        'prev': EnumProp(scrOrNone),
      },
      'screen_leave': {
        'screen': EnumProp(scr),
        'secs': _secs,
        'actions': _count,
      },
      'session_pause': pause,
      'activation': {'secs': _secs},
      if (features.isNotEmpty) ...{
        'feature_use': {'feature': EnumProp(features)},
        'feature_snapshot': {
          for (final f in features) 'f_$f': const BoolProp(),
          'features_used': IntProp(features.length),
        },
      },
      if (errorKinds.isNotEmpty)
        'error_shown': {
          'kind': EnumProp(errorKinds),
          'screen': EnumProp(scrOrNone),
        },
      if (lockedTargets.isNotEmpty)
        'locked_tap': {'target': EnumProp(lockedTargets)},
    };
    for (final k in events.keys) {
      if (coreEvents.contains(k)) {
        throw ArgumentError.value(k, 'events', 'is a core event');
      }
    }
    return TelemetryDictionary._(
      appVersion,
      Set.unmodifiable(languages),
      Set.unmodifiable(scr),
      Set.unmodifiable(features),
      Set.unmodifiable(errorKinds),
      Set.unmodifiable(lockedTargets),
      Map.unmodifiable(allCommon),
      Map.unmodifiable({...core, ...events}),
      Set.unmodifiable(events.keys),
      Map.unmodifiable(sessionPause),
    );
  }

  /// A flow (plan §6.3): `<name>_start` with [start] and `<name>_end` with
  /// `result` (from [results], which always includes [flowResults]), `secs`
  /// and [end]. Spread into `events:`.
  static Map<String, Map<String, TelemetryProp>> flow(
    String name, {
    Set<String> results = const {},
    Map<String, TelemetryProp> start = const {},
    Map<String, TelemetryProp> end = const {},
  }) =>
      {
        '${name}_start': start,
        '${name}_end': {
          'result': EnumProp({...flowResults, ...results}),
          'secs': _secs,
          ...end,
        },
      };

  /// The LiveOps events (LIVEOPS plan §6.2) for an app's [coreActions] (its
  /// main action, e.g. `photo_saved`), [drops] (drop ids as tokens, may be
  /// empty while the app has none) and [moments] (`happyMoment` names that
  /// may ask for a review). Spread into `events:`.
  ///
  /// - `core_action {action}`: the app's main action happened;
  /// - `paywall_view {}`: the purchase screen was shown;
  /// - `review_requested {moment}`: the native review dialog was asked for
  ///   (the store decides whether it shows);
  /// - `store_review_link {}`: the user tapped "Rate the app" in settings;
  /// - with [drops]: `drop_seen {drop}`, `drop_open {drop, via}`;
  /// - with [notifications]: `notif_optin {result}`, `notif_open {drop}`.
  static Map<String, Map<String, TelemetryProp>> liveOps({
    required Set<String> coreActions,
    Set<String> moments = const {},
    Set<String> drops = const {},
    bool notifications = false,
  }) =>
      {
        'core_action': {'action': EnumProp(coreActions)},
        'paywall_view': const {},
        if (moments.isNotEmpty)
          'review_requested': {'moment': EnumProp(moments)},
        'store_review_link': const {},
        if (drops.isNotEmpty) ...{
          'drop_seen': {'drop': EnumProp(drops)},
          'drop_open': {
            'drop': EnumProp(drops),
            'via': const EnumProp(TelemetryLiveOps.via),
          },
          if (notifications)
            'notif_open': {'drop': EnumProp(drops)},
        },
        if (notifications)
          'notif_optin': {
            'result': const EnumProp(TelemetryLiveOps.optinResults)
          },
      };

  bool isCore(String event) => coreEvents.contains(event);

  /// True when [props] carry every required property of the event plus the
  /// common ones, nothing else, and every value is one the dictionary allows.
  bool valid(String event, Map<String, Object?> props) {
    final own = events[event];
    if (own == null) return false;
    for (final e in props.entries) {
      final p = own[e.key] ?? common[e.key];
      if (p == null || !p.accepts(e.value)) return false;
    }
    for (final e in own.entries) {
      if (!e.value.optional && !props.containsKey(e.key)) return false;
    }
    for (final k in common.keys) {
      if (!props.containsKey(k)) return false;
    }
    return true;
  }

  /// What is wrong with the dictionary itself: names, value shapes, limits.
  /// Empty for a dictionary the collector will accept in full.
  List<String> get problems {
    final out = <String>[];
    void checkProps(String where, Map<String, TelemetryProp> props) {
      for (final MapEntry(:key, :value) in props.entries) {
        if (!kTelemetryPropName.hasMatch(key)) {
          out.add('$where: property name "$key"');
        }
        switch (value) {
          case EnumProp(:final values):
            if (values.isEmpty) out.add('$where.$key: empty enum');
            for (final v in values) {
              if (!kTelemetryToken.hasMatch(v)) {
                out.add('$where.$key: value "$v" is not a token');
              }
            }
          case IntProp(:final max):
            if (max < 0 || max > kTelemetryMaxInt) {
              out.add('$where.$key: max $max out of 0..$kTelemetryMaxInt');
            }
          case BoolProp():
          case CampaignProp():
            break;
        }
      }
    }

    checkProps('common', common);
    for (final MapEntry(:key, :value) in events.entries) {
      if (!kTelemetryEventName.hasMatch(key)) out.add('event name "$key"');
      checkProps(key, value);
      final dup = value.keys.where(common.containsKey);
      if (dup.isNotEmpty) out.add('$key: redefines common ${dup.join(', ')}');
      if (value.length + common.length > kTelemetryMaxProps) {
        out.add('$key: ${value.length + common.length} properties '
            '(max $kTelemetryMaxProps)');
      }
    }
    return out;
  }
}
