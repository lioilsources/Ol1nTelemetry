import 'package:ol1n_telemetry/ol1n_telemetry.dart';
import 'package:ol1n_telemetry/testing.dart';

const kTestVersion = '1.2.3';

/// A small app dictionary exercising every part of the core.
final testDictionary = TelemetryDictionary(
  appVersion: kTestVersion,
  languages: {'en', 'cs', 'pt_PT'},
  screens: {'home', 'deck', 'settings'},
  features: {'search', 'import', 'share'},
  errorKinds: {'network', 'storage'},
  lockedTargets: {'pro_deck'},
  common: {'mode': const EnumProp({'learn', 'review'})},
  sessionPause: {'cards': const IntProp(10000)},
  events: {
    'menu_ready': {'ms': const IntProp(3600000)},
    'deck_open': {
      'deck': const EnumProp({'animals', 'food'}),
      'owned': const BoolProp(),
    },
    ...TelemetryDictionary.flow('purchase',
        start: {'target': const EnumProp({'pro_deck'})},
        end: {'step': const IntProp(10)}),
    ...TelemetryDictionary.flow('quiz', results: {'done'}),
  },
);

/// One app process: a clock, a store that survives restarts, a sink.
class Harness {
  DateTime clock = DateTime(2026, 11, 14, 12);
  MemoryTelemetryStore store = MemoryTelemetryStore();
  FakeSink sink = FakeSink();
  bool hadData = false;
  String? campaign;
  int cards = 3;

  /// Start the app (a new process); the store is kept.
  Future<void> launch({bool suspended = false, bool tester = false}) async {
    await Telemetry.debugIdle();
    Telemetry.resetForTest();
    await Telemetry.init(
      app: 'test',
      appVersion: kTestVersion,
      dictionary: testDictionary,
      store: store,
      lang: () => 'en',
      tester: tester,
      hadDataBefore: () => hadData,
      common: () => {'mode': 'learn'},
      pauseProps: () => {'cards': cards},
      campaign: () => campaign,
      suspended: suspended,
      sink: sink,
      clock: () => clock,
      startTimer: false,
      observeLifecycle: false,
    );
  }

  void advance(Duration d) => clock = clock.add(d);

  List<TelemetryEvent> get queued => Telemetry.debugQueue;
  List<String> get names => [for (final e in queued) e.name];
  Map<String, Object> last(String name) =>
      queued.lastWhere((e) => e.name == name).props;
}
