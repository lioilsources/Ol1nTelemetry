import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';
import 'package:ol1n_telemetry/testing.dart';

import 'support.dart';

/// The test kit apps use: each check passes on a good app and fails on the
/// mistake it exists to catch.
void main() {
  group('doc', () {
    test('the skeleton is a matching doc', () {
      final doc = telemetryDocSkeleton(testDictionary);
      expect(telemetryDocProblems(testDictionary, doc), isEmpty);
    });

    test('Kirian format, Czech headings and drift are caught', () {
      final d = TelemetryDictionary(
        appVersion: '1.0.0',
        languages: {'en'},
        events: {
          'menu_ready': {'ms': const IntProp(3600000)},
        },
      );
      String doc({String extraCommon = '', String extraEvent = ''}) => '''
# Anonymous statistics

Intro with a table that is not part of the dictionary:

| `ignored` | x |

## Společné vlastnosti

| Vlastnost | Typ | Hodnoty |
|---|---|---|
| `app_version` | enum | verze |
| `platform` | enum | … |
| `lang` | enum | … |
| `session_band` | band | … |
| `days_band` | band | … |
| `first_session` | bool | … |
| `tester` | bool | … |
$extraCommon
## Události

### `app_open`

| `start` | enum | `cold`, `resume` |
| `session_band_first` | bool | |
| `days_band_first` | bool | |
| `day_first` | bool | |
| `week_first` | bool | |
| `month_first` | bool | |
| `install_week` | int | |
| `day_index` | int | |
| `campaign` | campaign | |

### `screen_view`

| `screen` | enum | |
| `prev` | enum | |

### `screen_leave`

| `screen` | enum | |
| `secs` | int | |
| `actions` | int | |

### `session_pause`

| `active_secs` | int | |
| `screen` | enum | |
| `screen_secs` | int | |

### `activation`

| `secs` | int | |

### `menu_ready`

| `ms` | int | |
$extraEvent
## Reading the data

| `not_a_prop` | ignored after the events section |
''';
      expect(telemetryDocProblems(d, doc()), isEmpty);
      expect(telemetryDocProblems(d, doc(extraCommon: '| `skin` | enum | |\n')),
          ['common properties: only in the doc: skin']);
      expect(
          telemetryDocProblems(
              d, doc(extraEvent: '| `load_ms` | int | |\n')),
          ['menu_ready: only in the doc: load_ms']);
      expect(
          telemetryDocProblems(
              d, doc(extraEvent: '\n### `purchase`\n\n| `x` | int | |\n')),
          ['events: only in the doc: purchase']);
      expect(telemetryDocProblems(d, doc().replaceAll('| `secs` | int | |\n', '')),
          ['screen_leave: not in the doc: secs', 'activation: not in the doc: secs']);
      expect(telemetryDocProblems(d, '# nothing'), hasLength(2));
    });
  });

  group('version', () {
    test('pubspec version without build number', () {
      expect(telemetryVersionProblems('2.3.4', 'name: x\nversion: 2.3.4+17\n'),
          isEmpty);
      expect(telemetryVersionProblems('2.3.3', 'name: x\nversion: 2.3.4+17\n'),
          ['version constant 2.3.3, pubspec 2.3.4']);
      expect(telemetryVersionProblems('2.3.4', 'name: x\n'), isNotEmpty);
    });
  });

  group('track calls', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('telemetry_kit'));
    tearDown(() => dir.deleteSync(recursive: true));

    void write(String src) => File('${dir.path}/a.dart').writeAsStringSync(src);

    test('literal names from the dictionary, every app event sent', () {
      write('''
void f(String name) {
  Telemetry.track('menu_ready', {'ms': 1});
  Telemetry.track(
    'deck_open', {'deck': 'animals', 'owned': true});
  final p = Telemetry.flow('purchase', {'target': 'pro_deck'});
  Telemetry.flow('quiz').end('ok');
}
''');
      expect(telemetryTrackCallProblems(testDictionary, libDir: dir.path),
          isEmpty);
    });

    test('a name in a variable, an unknown and an unsent event', () {
      write('''
void f(String name) {
  Telemetry.track(name);
  Telemetry.track('menu_ready', {'ms': 1});
  Telemetry.track('teleport');
}
''');
      final p = telemetryTrackCallProblems(testDictionary, libDir: dir.path);
      expect(p, contains(contains('needs a literal event name')));
      expect(p, contains('not in the dictionary: teleport'));
      expect(p, contains(contains('never sent: deck_open')));
    });

    test('LiveOps events need no call in lib (ol1n_liveops sends them)', () {
      final d = TelemetryDictionary(
        appVersion: '1.0.0',
        languages: {'cs'},
        screens: {'home'},
        events: {
          'deck_open': {'deck': const EnumProp({'animals'})},
          ...TelemetryDictionary.liveOps(
              coreActions: {'deck_done'}, moments: {'deck_done'}),
        },
      );
      write("void f() { Telemetry.track('deck_open', {'deck': 'animals'}); }");
      expect(telemetryTrackCallProblems(d, libDir: dir.path), isEmpty);
    });
  });

  test('FakeSink records batches', () async {
    final s = FakeSink();
    final e = TelemetryEvent('x', const {}, DateTime.utc(2026), 's', 1);
    expect(await s.send([e, e]), SinkResult.sent);
    s.result = SinkResult.retry;
    expect(await s.send([e]), SinkResult.retry);
    expect(s.batches.map((b) => b.length), [2, 1]);
    expect(s.sent, hasLength(3));
  });

  test('sample props are valid for every event', () {
    for (final name in testDictionary.events.keys) {
      expect(testDictionary.valid(name, telemetrySampleProps(testDictionary, name)),
          isTrue,
          reason: name);
    }
  });

  test('FileTelemetryStore keeps values in the given directory', () async {
    final dir = Directory.systemTemp.createTempSync('telemetry_store');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = FileTelemetryStore('${dir.path}/nested/telemetry');
    expect(await s.read('telemetry_queue'), isNull);
    await s.write('telemetry_queue', '[1]');
    await s.write('telemetry_queue', '[1,2]');
    expect(await FileTelemetryStore('${dir.path}/nested/telemetry')
        .read('telemetry_queue'), '[1,2]');
    await s.remove('telemetry_queue');
    await s.remove('telemetry_queue');
    expect(await s.read('telemetry_queue'), isNull);
    expect(() => s.read('../x'), throwsArgumentError);
  });
}
