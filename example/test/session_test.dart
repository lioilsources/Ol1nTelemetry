// One whole session through the real widgets.
//
//   flutter test --dart-define=TELEMETRY_DEBUG=true test/session_test.dart
//
// prints every event of the session (LogSink). Without the define the build
// has no sink and the same session records nothing.

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';
import 'package:ol1n_telemetry_example/main.dart';
import 'package:ol1n_telemetry_example/telemetry_dictionary.dart';

void main() {
  testWidgets('a session', (tester) async {
    Telemetry.resetForTest();
    await tester.runAsync(() => Telemetry.init(
          app: 'example',
          appVersion: kAppVersion,
          dictionary: exampleDictionary,
          store: MemoryTelemetryStore(),
          lang: () => 'en',
          common: () => {'theme': 'light'},
          startTimer: false,
        ));
    await tester.pumpWidget(const ExampleApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('search')));
    await tester.tap(find.byKey(const Key('pro')));
    await tester.tap(find.byKey(const Key('cards')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('rate')));
    await tester.tap(find.byKey(const Key('export')));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stats')),
        Telemetry.debugLog ? findsOneWidget : findsNothing);

    final names = [for (final e in Telemetry.debugQueue) e.name];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.runAsync(Telemetry.flush);

    if (Telemetry.debugLog) {
      expect(names, [
        'app_open',
        'screen_view',
        'feature_use',
        'locked_tap',
        'screen_leave',
        'screen_view',
        'card_rate',
        'activation',
        'export_start',
        'export_end',
        'screen_leave',
        'screen_view',
        'screen_leave',
        'screen_view',
      ]);
      expect(Telemetry.debugQueue, isEmpty, reason: 'printed and dropped');
    } else {
      expect(names, isEmpty);
      expect(Telemetry.isConfigured, isFalse);
    }
    Telemetry.resetForTest();
  });
}
