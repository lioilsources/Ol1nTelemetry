/// Test kit for apps (plan §5.3). Every check returns a list of problems,
/// empty when all is well, so it works with any test framework:
///
/// ```dart
/// expect(telemetryDocProblems(appDictionary, File('docs/telemetry.md').readAsStringSync()), isEmpty);
/// ```
///
/// Uses `dart:io`; import it from tests only.
library;

import 'dart:io';

import 'ol1n_telemetry.dart';

export 'src/store.dart' show MemoryTelemetryStore;

/// A sink that keeps what it is given and answers [result].
class FakeSink implements TelemetrySink {
  final List<List<TelemetryEvent>> batches = [];
  SinkResult result = SinkResult.sent;

  @override
  Future<SinkResult> send(List<TelemetryEvent> batch) async {
    batches.add(List.of(batch));
    return result;
  }

  List<TelemetryEvent> get sent => [for (final b in batches) ...b];
}

final _section = RegExp(r'^### `([a-z][a-z0-9_]*)`', multiLine: true);
final _row = RegExp(r'^\|\s*`([a-z][a-z0-9_]*)`\s*\|', multiLine: true);
final _commonHeading =
    RegExp(r'^## (Common properties|Společné vlastnosti)\s*$', multiLine: true);
final _eventsHeading = RegExp(r'^## (Events|Události)\s*$', multiLine: true);
final _h2 = RegExp(r'^## ', multiLine: true);

/// `docs/telemetry.md` lists exactly the dictionary: the rows of the
/// `## Common properties` table are [TelemetryDictionary.common], and under
/// `## Events` each `### \`event\`` section has one row per property.
/// Czech headings (`## Společné vlastnosti`, `## Události`) work too.
List<String> telemetryDocProblems(TelemetryDictionary d, String markdown) {
  final out = <String>[];
  final c = _commonHeading.firstMatch(markdown);
  final ev = _eventsHeading.firstMatch(markdown);
  if (c == null) out.add('doc: no "## Common properties" section');
  if (ev == null) out.add('doc: no "## Events" section');
  if (c == null || ev == null) return out;

  String block(int start) {
    final next = _h2.allMatches(markdown, start).firstOrNull;
    return markdown.substring(start, next?.start ?? markdown.length);
  }

  final common = {
    for (final m in _row.allMatches(block(c.end))) m.group(1)!,
  };
  _compare(out, 'common properties', common, d.common.keys.toSet());

  final eventsText = block(ev.end);
  final documented = <String, Set<String>>{};
  final heads = _section.allMatches(eventsText).toList();
  for (var i = 0; i < heads.length; i++) {
    final end = i + 1 < heads.length ? heads[i + 1].start : eventsText.length;
    final body = eventsText.substring(heads[i].end, end);
    documented[heads[i].group(1)!] = {
      for (final m in _row.allMatches(body)) m.group(1)!,
    };
  }
  _compare(out, 'events', documented.keys.toSet(), d.events.keys.toSet());
  for (final e in d.events.entries) {
    final doc = documented[e.key];
    if (doc != null) _compare(out, e.key, doc, e.value.keys.toSet());
  }
  return out;
}

void _compare(List<String> out, String what, Set<String> doc, Set<String> code) {
  final missing = code.difference(doc), extra = doc.difference(code);
  if (missing.isNotEmpty) out.add('$what: not in the doc: ${missing.join(', ')}');
  if (extra.isNotEmpty) out.add('$what: only in the doc: ${extra.join(', ')}');
}

/// No property is free text: every value is a whole number up to 10⁹, a
/// yes/no or a token from a fixed list; names and limits fit protocol v1.
List<String> telemetryDictionaryProblems(TelemetryDictionary d) => d.problems;

/// The app's version constant equals `version:` in [pubspecYaml] (without
/// the build number).
List<String> telemetryVersionProblems(String constant, String pubspecYaml) {
  final v = RegExp(r'^version:\s*([0-9][0-9A-Za-z.\-]*)', multiLine: true)
      .firstMatch(pubspecYaml)
      ?.group(1);
  if (v == null) return ['pubspec.yaml: no version'];
  return v == constant ? const [] : ['version constant $constant, pubspec $v'];
}

class _CountingHttp extends HttpOverrides {
  int clients = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    throw StateError('telemetry: network call in a test');
  }
}

/// A build without `TELEMETRY_KEY` (tests run without `--dart-define`) makes
/// no network call and touches no storage, whatever the app does.
///
/// [common] and [pauseProps] default to sample values from the dictionary.
Future<List<String>> telemetryNoKeyProblems(TelemetryDictionary d,
    {Map<String, Object> Function()? common,
    Map<String, Object> Function()? pauseProps}) async {
  final out = <String>[];
  if (Telemetry.defaultSink('test') != null) {
    out.add('this test run has a sink: run tests without TELEMETRY_KEY, '
        'TELEMETRY_HOST and TELEMETRY_DEBUG');
  }
  final store = MemoryTelemetryStore();
  final http = _CountingHttp();
  await HttpOverrides.runWithHttpOverrides(() async {
    Telemetry.resetForTest();
    await Telemetry.init(
      app: 'test',
      appVersion: d.appVersion,
      dictionary: d,
      store: store,
      lang: () => d.languages.first,
      common: common ?? () => _samples(d.common, core: true),
      pauseProps: pauseProps ?? () => _samples(d.sessionPause),
      startTimer: false,
      observeLifecycle: false,
    );
    if (Telemetry.isConfigured) out.add('Telemetry.isConfigured is true');
    _exercise(d);
    Telemetry.appPaused();
    Telemetry.appResumed();
    await Telemetry.appQuitting();
    await Telemetry.flush();
    await Telemetry.debugIdle();
    if (Telemetry.debugQueue.isNotEmpty) out.add('events were queued');
    Telemetry.resetForTest();
  }, http);
  if (http.clients > 0) out.add('${http.clients} network client(s) created');
  if (store.operations > 0) out.add('${store.operations} store operation(s)');
  return out;
}

/// Switched off means nothing: the queue is wiped in memory and in the
/// store, nothing more is sent, and it stays off on the next launch.
///
/// [common] and [pauseProps] default to sample values from the dictionary.
Future<List<String>> telemetryOffProblems(TelemetryDictionary d,
    {Map<String, Object> Function()? common,
    Map<String, Object> Function()? pauseProps}) async {
  final out = <String>[];
  final store = MemoryTelemetryStore();
  final sink = FakeSink()..result = SinkResult.retry;
  Future<void> start() => Telemetry.init(
        app: 'test',
        appVersion: d.appVersion,
        dictionary: d,
        store: store,
        lang: () => d.languages.first,
        common: common ?? () => _samples(d.common, core: true),
        pauseProps: pauseProps ?? () => _samples(d.sessionPause),
        sink: sink,
        startTimer: false,
        observeLifecycle: false,
      );
  Telemetry.resetForTest();
  await start();
  _exercise(d);
  Telemetry.appPaused();
  await Telemetry.debugIdle();
  await Telemetry.setEnabled(false);
  if (Telemetry.debugQueue.isNotEmpty) out.add('queue not wiped');
  for (final k in const ['telemetry_queue', 'telemetry_pending']) {
    if (store.values.containsKey(k)) out.add('$k still in the store');
  }
  sink.result = SinkResult.sent;
  final before = sink.sent.length;
  Telemetry.appResumed();
  _exercise(d);
  await Telemetry.flush();
  if (sink.sent.length != before) out.add('events sent while off');
  Telemetry.resetForTest();
  await start();
  if (Telemetry.isEnabled) out.add('not off after a restart');
  _exercise(d);
  await Telemetry.flush();
  if (Telemetry.debugQueue.isNotEmpty || sink.sent.length != before) {
    out.add('events recorded after a restart while off');
  }
  Telemetry.resetForTest();
  return out;
}

/// Calls every core helper once with values from the dictionary.
void _exercise(TelemetryDictionary d) {
  final screens = d.screens.toList();
  Telemetry.screen(screens.first);
  if (screens.length > 1) Telemetry.screen(screens[1]);
  if (d.features.isNotEmpty) Telemetry.feature(d.features.first);
  if (d.errorKinds.isNotEmpty) Telemetry.errorShown(d.errorKinds.first);
  if (d.lockedTargets.isNotEmpty) Telemetry.lockedTap(d.lockedTargets.first);
  Telemetry.activation();
}

/// The app's code under [libDir] names its events literally in
/// `Telemetry.track('…'` and `Telemetry.flow('…'`, sends only dictionary
/// events, and sends every app event of the dictionary somewhere. LiveOps
/// events ([TelemetryLiveOps.packageEvents]) are sent by `ol1n_liveops`, so
/// they need no call in `lib/`.
List<String> telemetryTrackCallProblems(TelemetryDictionary d,
    {String libDir = 'lib'}) {
  final out = <String>[];
  final sent = <String>{};
  final track = RegExp(r"Telemetry\.track\(\s*'([a-z][a-z0-9_]*)'");
  final flow = RegExp(r"Telemetry\.flow\(\s*'([a-z][a-z0-9_]*)'");
  final anyTrack = RegExp(r'Telemetry\.(track|flow)\(');
  for (final f in Directory(libDir).listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final src = f.readAsStringSync();
    for (final m in track.allMatches(src)) {
      sent.add(m.group(1)!);
    }
    for (final m in flow.allMatches(src)) {
      sent
        ..add('${m.group(1)}_start')
        ..add('${m.group(1)}_end');
    }
    final calls = anyTrack.allMatches(src).length;
    final literal = track.allMatches(src).length + flow.allMatches(src).length;
    if (calls != literal) {
      out.add('${f.path}: Telemetry.track/flow needs a literal event name');
    }
  }
  final unknown = sent.difference(d.events.keys.toSet());
  if (unknown.isNotEmpty) out.add('not in the dictionary: ${unknown.join(', ')}');
  final unused =
      d.appEvents.difference(sent).difference(TelemetryLiveOps.packageEvents);
  if (unused.isNotEmpty) out.add('never sent: ${unused.join(', ')}');
  return out;
}

/// A `docs/telemetry.md` skeleton in the expected format, with every
/// property of [d]. Fill in the descriptions; keep the headings and the
/// first column as they are.
String telemetryDocSkeleton(TelemetryDictionary d) {
  final b = StringBuffer()
    ..writeln('## Common properties')
    ..writeln()
    ..writeln('Sent with every event.')
    ..writeln();
  void table(Map<String, TelemetryProp> props) {
    b
      ..writeln('| Property | Type | Values |')
      ..writeln('|---|---|---|');
    for (final MapEntry(:key, :value) in props.entries) {
      final values = switch (value) {
        EnumProp(:final values) => values.map((v) => '`$v`').join(', '),
        IntProp(:final max, :final optional) =>
          optional ? 'optional, 0–$max' : '0–$max',
        BoolProp() => 'yes/no',
        CampaignProp() => 'optional, `^[a-z0-9-]{1,24}\$`',
      };
      b.writeln('| `$key` | ${value.docType} | $values |');
    }
    b.writeln();
  }

  table(d.common);
  b
    ..writeln('## Events')
    ..writeln();
  for (final MapEntry(:key, :value) in d.events.entries) {
    b
      ..writeln('### `$key`')
      ..writeln()
      ..writeln(d.isCore(key) ? 'Core event (ol1n_telemetry).' : 'TODO: when.')
      ..writeln();
    table(value);
  }
  return b.toString();
}

/// Valid properties for [event], for app tests that build events by hand.
Map<String, Object> telemetrySampleProps(
        TelemetryDictionary d, String event) =>
    {..._samples(d.common), ..._samples(d.events[event]!)};

Object _sample(TelemetryProp p) => switch (p) {
      EnumProp(:final values) => values.first,
      IntProp() => 0,
      BoolProp() => false,
      CampaignProp() => 'qr',
    };

/// A value for every required property; with [core], the app's own only.
Map<String, Object> _samples(Map<String, TelemetryProp> props,
        {bool core = false}) =>
    {
      for (final e in props.entries)
        if (!e.value.optional &&
            !(core && TelemetryDictionary.coreCommon.contains(e.key)))
          e.key: _sample(e.value),
    };
