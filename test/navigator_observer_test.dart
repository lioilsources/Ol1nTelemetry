import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';
import 'package:ol1n_telemetry/testing.dart';

import 'support.dart';

void main() {
  final observer = TelemetryNavigatorObserver({
    '/': 'home',
    '/deck': 'deck',
    '/deck/:id': 'deck',
    '/settings': 'settings',
  });

  test('route names map to screens; values never leave', () {
    expect(observer.screenOfName('/'), 'home');
    expect(observer.screenOfName('/deck'), 'deck');
    expect(observer.screenOfName('/deck/animals-42'), 'deck');
    expect(observer.screenOfName('/deck/animals?x=1'), 'deck');
    expect(observer.screenOfName('/deck/a/b'), 'other');
    expect(observer.screenOfName('/story/123'), 'other');
    expect(observer.screenOfName(null), 'other');
    expect(observer.screenOfName(''), 'other');
  });

  testWidgets('push, dialog, pop and replace report page screens',
      (tester) async {
    Telemetry.resetForTest();
    await tester.runAsync(() => Telemetry.init(
          app: 'test',
          appVersion: kTestVersion,
          dictionary: testDictionary,
          store: MemoryTelemetryStore(),
          lang: () => 'en',
          common: () => {'mode': 'learn'},
          pauseProps: () => {'cards': 0},
          sink: FakeSink()..result = SinkResult.retry,
          startTimer: false,
          observeLifecycle: false,
        ));
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Navigator(
        key: nav,
        observers: [observer],
        initialRoute: '/',
        onGenerateRoute: (s) => PageRouteBuilder<void>(
            settings: s, pageBuilder: (_, _, _) => Text(s.name ?? '')),
      ),
    ));
    expect(Telemetry.debugScreen, 'home');

    unawaited(nav.currentState!.pushNamed('/deck/42'));
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'deck');

    unawaited(showGeneralDialog<void>(
        context: nav.currentContext!,
        pageBuilder: (_, _, _) => const Text('d')));
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'deck');
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'deck');

    unawaited(nav.currentState!.pushNamed('/unknown/route'));
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'other');

    unawaited(nav.currentState!.pushReplacementNamed('/settings'));
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'settings');

    nav.currentState!.pop(); // the stack is home, deck, settings
    await tester.pumpAndSettle();
    expect(Telemetry.debugScreen, 'deck');

    final views = [
      for (final e in Telemetry.debugQueue)
        if (e.name == 'screen_view') '${e.props['prev']}>${e.props['screen']}'
    ];
    expect(views, [
      'none>home',
      'home>deck',
      'deck>other',
      'other>settings',
      'settings>deck',
    ]);
    for (final e in Telemetry.debugQueue) {
      expect('${e.props}', isNot(contains('42')));
    }
    Telemetry.resetForTest();
  });
}
