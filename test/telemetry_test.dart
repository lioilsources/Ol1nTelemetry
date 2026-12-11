import 'dart:io';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';
import 'package:ol1n_telemetry/src/engine.dart' show TelemetryEngine;
import 'package:ol1n_telemetry/testing.dart';

import 'support.dart';

/// Plan §4, §6: bands, queue and its limit, no key → no network, off →
/// nothing, sessions and cohorts, screens, features, flows parked in the
/// background, kids mode. Ported from Kirian (`feat/telemetry`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;
  setUp(() => h = Harness());
  tearDown(Telemetry.resetForTest);

  group('bands', () {
    test('sessions', () {
      expect([
        for (final n in [1, 2, 3, 5, 6, 10, 11, 500]) TelemetryBands.session(n)
      ], [
        '1', '2', '3-5', '3-5', '6-10', '6-10', '11+', '11+'
      ]);
    });
    test('days since install', () {
      expect([
        for (final d in [0, 1, 2, 6, 7, 29, 30, 400]) TelemetryBands.daysSince(d)
      ], [
        '0', '1', '2-6', '2-6', '7-29', '7-29', '30+', '30+'
      ]);
      expect(TelemetryBands.daysSince(0, legacy: true), 'pre');
      expect(TelemetryBands.daysSince(40, legacy: true), 'pre');
    });
    test('calendar ids: local day, Monday weeks, months', () {
      int day(int y, int m, int d) => TelemetryCalendar.day(DateTime(y, m, d, 23, 59));
      expect(TelemetryCalendar.day(DateTime(1970, 1, 1)), 0);
      expect(TelemetryCalendar.week(day(1970, 1, 4)), 0); // Sunday
      expect(TelemetryCalendar.week(day(1970, 1, 5)), 1); // Monday
      expect(TelemetryCalendar.monday(1), DateTime.utc(1970, 1, 5));
      expect(TelemetryCalendar.monday(TelemetryCalendar.week(day(2026, 12, 6))),
          DateTime.utc(2026, 11, 30)); // Sunday belongs to the week before
      // 2026-11-29 is a Sunday, 2026-11-30 a Monday, 2026-12-01 a Tuesday.
      expect(TelemetryCalendar.week(day(2026, 11, 29)),
          isNot(TelemetryCalendar.week(day(2026, 11, 30))));
      expect(TelemetryCalendar.week(day(2026, 11, 30)),
          TelemetryCalendar.week(day(2026, 12, 1)));
      expect(TelemetryCalendar.month(day(2026, 11, 30)),
          isNot(TelemetryCalendar.month(day(2026, 12, 1))));
      expect(TelemetryCalendar.month(day(2026, 12, 1)),
          TelemetryCalendar.month(day(2026, 12, 31)));
      expect(TelemetryCalendar.month(day(2026, 12, 31)),
          isNot(TelemetryCalendar.month(day(2027, 1, 1))));
    });
    test('locale ids', () {
      expect(telemetryLocaleId(const Locale('en')), 'en');
      expect(telemetryLocaleId(const Locale('pt', 'PT')), 'pt_PT');
      expect(
          telemetryLocaleId(
              const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')),
          'zh_Hant');
    });
  });

  group('dictionary', () {
    test('is safe: no free text, protocol limits', () {
      expect(telemetryDictionaryProblems(testDictionary), isEmpty);
    });

    test('the core is complete', () {
      expect(testDictionary.common.keys,
          containsAll(TelemetryDictionary.coreCommon));
      expect(testDictionary.events.keys,
          containsAll(TelemetryDictionary.coreEvents));
      expect(testDictionary.events['app_open']!.keys,
          {
            'start',
            'session_band_first',
            'days_band_first',
            'day_first',
            'week_first',
            'month_first',
            'install_week',
            'day_index',
            'campaign',
          });
      expect(testDictionary.events['session_pause']!.keys,
          {'active_secs', 'screen', 'screen_secs', 'cards'});
      expect(testDictionary.events['feature_snapshot']!.keys,
          {'f_search', 'f_import', 'f_share', 'features_used'});
      expect(testDictionary.events['purchase_end']!.keys,
          {'result', 'secs', 'step'});
      expect(
          (testDictionary.events['quiz_end']!['result']! as EnumProp).values,
          {'ok', 'cancel', 'error', 'background', 'done'});
    });

    test('the LiveOps vocabulary', () {
      final full = TelemetryDictionary.liveOps(
        coreActions: {'photo_saved'},
        moments: {'photo_saved'},
        drops: {'carnival_2027'},
        notifications: true,
      );
      expect(full.keys, {
        'core_action',
        'paywall_view',
        'review_requested',
        'store_review_link',
        'drop_seen',
        'drop_open',
        'notif_open',
        'notif_optin',
      });
      final bare = TelemetryDictionary.liveOps(coreActions: {'run_finished'});
      expect(bare.keys, {'core_action', 'paywall_view', 'store_review_link'});

      final d = TelemetryDictionary(
        appVersion: kTestVersion,
        languages: {'en'},
        common: {'tier': TelemetryLiveOps.tierProp},
        events: full,
      );
      expect(d.problems, isEmpty);
      final base = telemetrySampleProps(d, 'drop_open');
      expect(d.valid('drop_open', {...base, 'via': 'cpp'}), isTrue);
      expect(d.valid('drop_open', {...base, 'via': 'email'}), isFalse);
      expect(
          d.valid('core_action',
              {...telemetrySampleProps(d, 'core_action'), 'tier': 'gold'}),
          isFalse);
    });

    test('optional parts appear only when the app names them', () {
      final d = TelemetryDictionary(appVersion: '1.0.0', languages: {'en'});
      expect(d.events.keys.toSet(), {
        'app_open',
        'screen_view',
        'screen_leave',
        'session_pause',
        'activation',
      });
      expect(d.screens, {'other'});
    });

    test('the app cannot redefine the core', () {
      expect(
          () => TelemetryDictionary(
              appVersion: '1',
              languages: {'en'},
              events: {'app_open': {}}),
          throwsArgumentError);
      expect(
          () => TelemetryDictionary(
              appVersion: '1',
              languages: {'en'},
              common: {'lang': const EnumProp({'x'})}),
          throwsArgumentError);
      expect(
          () => TelemetryDictionary(
              appVersion: '1',
              languages: {'en'},
              sessionPause: {'screen': const BoolProp()}),
          throwsArgumentError);
    });

    test('problems are reported', () {
      final d = TelemetryDictionary(
        appVersion: '1.0.0',
        languages: {'en', 'free text'},
        events: {
          'Bad': {},
          'big': {'n': const IntProp(2000000000)},
          'wide': {for (var i = 0; i < 30; i++) 'p$i': const BoolProp()},
        },
      );
      final p = telemetryDictionaryProblems(d);
      expect(p, contains(contains('"free text" is not a token')));
      expect(p, contains('event name "Bad"'));
      expect(p, contains(contains('big.n: max')));
      expect(p, contains(contains('wide: 37 properties')));
    });

    test('no free text, no unknown key gets through', () {
      final props = telemetrySampleProps(testDictionary, 'app_open');
      expect(testDictionary.valid('app_open', props), isTrue);
      final r = Random(7);
      for (var i = 0; i < 20; i++) {
        final text = String.fromCharCodes(
            [for (var k = 0; k < 8; k++) 97 + r.nextInt(26)]);
        expect(testDictionary.valid('app_open', {...props, 'start': text}),
            isFalse);
        expect(testDictionary.valid('app_open', {...props, 'lang': text}),
            isFalse);
      }
      expect(testDictionary.valid('app_open', {...props, 'name': 'x'}), isFalse);
      expect(testDictionary.valid('app_open', {...props}..remove('start')),
          isFalse);
      expect(testDictionary.valid('app_open', {...props}..remove('lang')),
          isFalse);
      expect(testDictionary.valid('renamed', props), isFalse);
      expect(testDictionary.valid('app_open', {...props, 'start': 3}), isFalse);
      expect(
          testDictionary.valid('app_open', {...props, 'campaign': 'cz-brno-1'}),
          isTrue);
      for (final c in ['CZ', 'a b', 'x' * 25, '', 'brno_1']) {
        expect(testDictionary.valid('app_open', {...props, 'campaign': c}),
            isFalse,
            reason: c);
      }
    });

    test('the package version matches pubspec.yaml', () {
      expect(
          telemetryVersionProblems(
              kOl1nTelemetryVersion, File('pubspec.yaml').readAsStringSync()),
          isEmpty);
      expect(telemetryVersionProblems('1.0.0', 'version: 1.0.1+4\n'),
          isNotEmpty);
      expect(telemetryVersionProblems('1.0.1', 'version: 1.0.1+4\n'), isEmpty);
    });
  });

  group('no key, no network', () {
    test('a build without TELEMETRY_KEY has no sink', () {
      expect(Telemetry.defaultSink('test'), isNull);
      expect(Telemetry.isConfigured, isFalse);
    });

    test('nothing touches the network or the store', () async {
      expect(await telemetryNoKeyProblems(testDictionary), isEmpty);
    });

    test('a client nobody initialised records nothing', () {
      Telemetry.track('menu_ready', {'ms': 1});
      Telemetry.screen('home');
      Telemetry.flow('purchase').end('ok');
      expect(Telemetry.debugQueue, isEmpty);
      expect(Telemetry.isEnabled, isTrue);
    });
  });

  group('queue', () {
    test('keeps at most 500, dropping the oldest; time is creation time',
        () async {
      await h.launch();
      for (var i = 0; i < 600; i++) {
        h.advance(const Duration(seconds: 1));
        Telemetry.track('menu_ready', {'ms': i});
      }
      expect(h.queued.length, TelemetryEngine.maxQueue);
      expect(h.queued.first.props['ms'], 100);
      expect(h.queued.last.at, h.clock);
    });

    test('sends in batches of 50 and keeps what failed', () async {
      await h.launch();
      for (var i = 0; i < 120; i++) {
        Telemetry.track('menu_ready', {'ms': i});
      }
      h.sink.result = SinkResult.retry;
      await Telemetry.flush();
      expect(h.sink.batches.length, 1);
      expect(h.queued.length, 121); // app_open + 120

      h.sink.result = SinkResult.sent;
      await Telemetry.flush();
      expect([for (final b in h.sink.batches.skip(1)) b.length], [50, 50, 21]);
      expect(h.queued, isEmpty);
    });

    test('a rejected batch is dropped, not retried forever', () async {
      await h.launch();
      Telemetry.track('menu_ready', {'ms': 1});
      h.sink.result = SinkResult.drop;
      await Telemetry.flush();
      expect(h.queued, isEmpty);
    });

    test('a failing sink is a retry', () async {
      await h.launch();
      h.sink = FakeSink();
      Telemetry.resetForTest();
      await Telemetry.init(
        app: 'test',
        appVersion: kTestVersion,
        dictionary: testDictionary,
        store: h.store,
        lang: () => 'en',
        common: () => {'mode': 'learn'},
        pauseProps: () => {'cards': 0},
        sink: _ThrowingSink(),
        startTimer: false,
        observeLifecycle: false,
      );
      Telemetry.track('menu_ready', {'ms': 1});
      await Telemetry.flush();
      expect(Telemetry.debugQueue, isNotEmpty);
    });

    test('survives a restart, still validated', () async {
      await h.launch();
      h.sink.result = SinkResult.retry; // offline
      Telemetry.track('menu_ready', {'ms': 7});
      Telemetry.appPaused(); // persists
      await Telemetry.debugIdle();
      await h.launch();
      expect(h.names,
          containsAllInOrder(['app_open', 'menu_ready', 'session_pause', 'app_open']));
    });

    test('a corrupt or foreign queue on disk is ignored', () async {
      h.store.values['telemetry_queue'] = '{not json';
      await h.launch();
      expect(h.names, ['app_open']);
      h.store.values['telemetry_queue'] =
          '[{"n":"pilot_named","t":"2026-11-14T10:00:00Z","s":"x","i":1,"p":{"name":"Zed"}}]';
      await h.launch();
      expect(h.names, ['app_open']);
    });

    test('events are validated: a bad one is refused', () async {
      await h.launch();
      expect(() => Telemetry.track('menu_ready', {'ms': 'fast'}),
          throwsA(isA<AssertionError>()));
      expect(() => Telemetry.track('nope'), throwsA(isA<AssertionError>()));
      expect(() => Telemetry.screen('Home Screen'),
          throwsA(isA<AssertionError>()));
      expect(() => Telemetry.feature('teleport'),
          throwsA(isA<AssertionError>()));
    });

    test('order i counts from 1 in every session', () async {
      await h.launch();
      Telemetry.screen('home');
      Telemetry.track('menu_ready', {'ms': 1});
      expect([for (final e in h.queued) e.seq], [1, 2, 3]);
      Telemetry.appPaused();
      h.advance(const Duration(minutes: 31));
      Telemetry.appResumed();
      final s2 = h.queued.where((e) => e.session == Telemetry.debugSessionId);
      expect([for (final e in s2) e.seq], [1, 2]); // app_open, screen_view
      expect(h.queued.map((e) => e.toJson()['i']), everyElement(isPositive));
    });
  });

  group('off', () {
    test('the kit check passes', () async {
      expect(await telemetryOffProblems(testDictionary), isEmpty);
    });

    test('switching off wipes the queue and stops sending at once', () async {
      await h.launch();
      Telemetry.track('menu_ready', {'ms': 1});
      Telemetry.flow('purchase', {'target': 'pro_deck'});
      Telemetry.appPaused();
      await Telemetry.debugIdle();
      await Telemetry.setEnabled(false);
      expect(h.queued, isEmpty);
      expect(h.store.values['telemetry_queue'], isNull);
      expect(h.store.values['telemetry_pending'], isNull);
      expect(h.store.values['telemetry_enabled'], 'false');
      expect(Telemetry.isEnabled, isFalse);

      final before = h.sink.sent.length;
      Telemetry.appResumed();
      Telemetry.track('menu_ready', {'ms': 2});
      await Telemetry.flush();
      expect(h.queued, isEmpty);
      expect(h.sink.sent.length, before);
    });

    test('stays off across launches, and on again works', () async {
      await h.launch();
      await Telemetry.setEnabled(false);
      await h.launch();
      expect(Telemetry.isEnabled, isFalse);
      expect(h.queued, isEmpty);
      await Telemetry.setEnabled(true);
      Telemetry.track('menu_ready', {'ms': 1});
      expect(h.names, ['menu_ready']);
    });
  });

  group('sessions', () {
    test('a fresh install: session 1, day 0, first session', () async {
      await h.launch();
      final open = h.queued.single;
      expect(open.name, 'app_open');
      expect(open.props, {
        'start': 'cold',
        'session_band_first': true,
        'days_band_first': true,
        'day_first': true,
        'week_first': true,
        'month_first': true,
        'install_week': TelemetryCalendar.week(TelemetryCalendar.day(h.clock)),
        'day_index': 0,
        'app_version': kTestVersion,
        'platform': 'android', // flutter_test's default target platform
        'lang': 'en',
        'tester': false,
        'mode': 'learn',
        'session_band': '1',
        'days_band': '0',
        'first_session': true,
      });
      expect(open.session, matches(RegExp(r'^[0-9a-f]{32}$')));
    });

    test('someone who used the app before measuring is not new', () async {
      h.hadData = true;
      await h.launch();
      final p = h.last('app_open');
      expect(p['days_band'], 'pre');
      expect(p['first_session'], isFalse);
      expect(p['days_band_first'], isTrue);
      h.hadData = false; // asked only once
      await h.launch();
      expect(h.last('app_open')['days_band'], 'pre');
      expect(h.last('app_open')['days_band_first'], isFalse);
    });

    test('band firsts count each install once per band', () async {
      final seen = <String>[];
      final days = [0, 0, 1, 1, 3, 3, 8, 9, 9, 31, 31, 32];
      for (var n = 0; n < days.length; n++) {
        h.clock = DateTime(2026, 11, 14, 12).add(Duration(days: days[n]));
        await h.launch();
        final p = h.last('app_open');
        seen.add('${p['session_band']}${p['session_band_first'] == true ? '*' : ''}'
            '/${p['days_band']}${p['days_band_first'] == true ? '*' : ''}');
      }
      expect(seen, [
        '1*/0*', '2*/0', '3-5*/1*', '3-5/1', '3-5/2-6*', '6-10*/2-6',
        '6-10/7-29*', '6-10/7-29', '6-10/7-29', '6-10/30+*', '11+*/30+',
        '11+/30+',
      ]);
    });

    test('cohort rides on the first app_open of each day only', () async {
      h.clock = DateTime(2026, 11, 14, 9); // Saturday
      await h.launch();
      final week = h.last('app_open')['install_week'];
      expect(TelemetryCalendar.monday(week as int), DateTime.utc(2026, 11, 9));
      final seen = <String>[];
      for (final d in [
        DateTime(2026, 11, 14, 20),
        DateTime(2026, 11, 15, 9),
        DateTime(2026, 11, 21, 9),
        DateTime(2028, 1, 1, 9),
      ]) {
        h.clock = d;
        await h.launch();
        final p = h.last('app_open');
        expect(p['install_week'], p.containsKey('day_index') ? week : isNull);
        seen.add('${p['day_index'] ?? '-'}');
      }
      expect(seen, ['-', '1', '7', '400']);
    });

    test('no cohort for installs that predate measuring', () async {
      h.hadData = true;
      await h.launch();
      expect(h.last('app_open').containsKey('install_week'), isFalse);
      expect(h.last('app_open').containsKey('day_index'), isFalse);
    });

    test('day, week and month firsts: DAU, WAU and MAU without an id',
        () async {
      String flags() {
        final p = h.last('app_open');
        return [
          if (p['day_first'] == true) 'D',
          if (p['week_first'] == true) 'W',
          if (p['month_first'] == true) 'M',
        ].join();
      }

      final seen = <String>[];
      // Sat 14. 11., again, Sun 15., Mon 16., Mon 30., Tue 1. 12.
      for (final d in [
        DateTime(2026, 11, 14, 9),
        DateTime(2026, 11, 14, 20),
        DateTime(2026, 11, 15, 9),
        DateTime(2026, 11, 16, 9),
        DateTime(2026, 11, 30, 9),
        DateTime(2026, 12, 1, 9),
      ]) {
        h.clock = d;
        await h.launch();
        seen.add(flags());
      }
      expect(seen, ['DWM', '', 'D', 'DW', 'DW', 'DM']);

      // A resumed session the same day is not a new day.
      h.advance(const Duration(hours: 1));
      Telemetry.appPaused();
      h.advance(const Duration(hours: 1));
      Telemetry.appResumed();
      expect(h.last('app_open')['start'], 'resume');
      expect(flags(), '');
      // The next morning it is.
      Telemetry.appPaused();
      h.advance(const Duration(hours: 20));
      Telemetry.appResumed();
      expect(flags(), 'D');
    });

    test('more than 30 minutes away starts a new session; less does not',
        () async {
      await h.launch();
      Telemetry.screen('deck');
      final first = Telemetry.debugSessionId;
      h.advance(const Duration(minutes: 5));
      Telemetry.appPaused();
      h.advance(const Duration(minutes: 10));
      Telemetry.appResumed();
      expect(Telemetry.debugSessionId, first);
      expect(h.names.where((n) => n == 'app_open'), hasLength(1));

      Telemetry.appPaused();
      h.advance(const Duration(minutes: 31));
      Telemetry.appResumed();
      expect(Telemetry.debugSessionId, isNot(first));
      final open = h.queued.firstWhere(
          (e) => e.name == 'app_open' && e.session == Telemetry.debugSessionId);
      expect(open.props['start'], 'resume');
      expect(open.props['session_band'], '2');
      expect(open.props['session_band_first'], isTrue);
      expect(h.queued.last.name, 'screen_view');
      expect(h.queued.last.props['prev'], 'none');
      await Telemetry.debugIdle();
      expect(h.store.values['telemetry_sessions'], '2');
    });

    test('session_pause: foreground time, screen, screen time, app props',
        () async {
      await h.launch();
      h.advance(const Duration(seconds: 10));
      Telemetry.screen('deck');
      h.advance(const Duration(seconds: 25));
      Telemetry.appPaused();
      h.advance(const Duration(minutes: 10)); // background does not count
      Telemetry.appResumed();
      h.advance(const Duration(seconds: 5));
      h.cards = 9;
      Telemetry.appPaused();
      final pause = h.last('session_pause');
      expect(pause['active_secs'], 40);
      expect(pause['screen'], 'deck');
      expect(pause['screen_secs'], 30);
      expect(pause['cards'], 9);
    });

    test('pausing twice or resuming without a pause is harmless', () async {
      await h.launch();
      Telemetry.appResumed();
      Telemetry.appPaused();
      Telemetry.appPaused();
      expect(h.names.where((n) => n == 'session_pause'), hasLength(1));
    });

    test('a pause sends at once', () async {
      await h.launch();
      Telemetry.appPaused();
      await Telemetry.debugIdle();
      await Future<void>.delayed(Duration.zero);
      expect([for (final e in h.sink.sent) e.name], ['app_open', 'session_pause']);
    });

    test('the session id never reaches the store outside unsent events',
        () async {
      await h.launch();
      Telemetry.screen('home');
      Telemetry.feature('search');
      Telemetry.activation();
      Telemetry.appPaused();
      await Telemetry.flush();
      await Telemetry.debugIdle();
      expect(h.store.values.keys.toSet(), {
        'telemetry_install_day',
        'telemetry_legacy',
        'telemetry_sessions',
        'telemetry_days_band',
        'telemetry_last_open_day',
        'telemetry_features',
        'telemetry_activated',
      });
      for (final v in h.store.values.values) {
        expect(v, isNot(contains(Telemetry.debugSessionId!)));
      }
    });

    test('a tester build and a tester device are marked', () async {
      await h.launch(tester: true);
      expect(h.last('app_open')['tester'], isTrue);
      await h.launch();
      expect(h.last('app_open')['tester'], isFalse);
      await Telemetry.setTesterDevice(true);
      await h.launch();
      expect(h.last('app_open')['tester'], isTrue);
    });
  });

  group('campaign', () {
    test('goes out on the first app_open of a new install only', () async {
      h.campaign = 'cz-brno-01';
      await h.launch();
      expect(h.last('app_open')['campaign'], 'cz-brno-01');
      await h.launch();
      expect(h.last('app_open').containsKey('campaign'), isFalse);
    });

    test('anything not shaped like a campaign is left out', () async {
      h.campaign = 'utm_source=google&x=1';
      await h.launch();
      expect(h.last('app_open').containsKey('campaign'), isFalse);
    });
  });

  group('screens', () {
    test('view and leave with seconds and app actions', () async {
      await h.launch();
      Telemetry.screen('home');
      h.advance(const Duration(seconds: 12));
      Telemetry.track('deck_open', {'deck': 'animals', 'owned': true});
      Telemetry.feature('search');
      Telemetry.lockedTap('pro_deck');
      Telemetry.errorShown('network');
      Telemetry.screen('home'); // same screen: nothing
      Telemetry.screen('deck');
      expect(h.names, [
        'app_open',
        'screen_view',
        'deck_open',
        'feature_use',
        'locked_tap',
        'error_shown',
        'screen_leave',
        'screen_view',
      ]);
      final leave = h.last('screen_leave');
      expect(leave['screen'], 'home');
      expect(leave['secs'], 12);
      expect(leave['actions'], 3);
      expect(h.last('screen_view')['prev'], 'home');
      expect(h.last('error_shown')['screen'], 'home');
    });

    test('time in the background does not count', () async {
      await h.launch();
      Telemetry.screen('home');
      h.advance(const Duration(seconds: 3));
      Telemetry.appPaused();
      h.advance(const Duration(minutes: 20));
      Telemetry.appResumed();
      h.advance(const Duration(seconds: 4));
      Telemetry.screen('deck');
      expect(h.last('screen_leave')['secs'], 7);
    });
  });

  group('features and activation', () {
    test('feature_use once per session', () async {
      await h.launch();
      Telemetry.feature('search');
      Telemetry.feature('search');
      Telemetry.feature('share');
      expect(h.names.where((n) => n == 'feature_use'), hasLength(2));
      Telemetry.appPaused();
      h.advance(const Duration(hours: 1));
      Telemetry.appResumed();
      Telemetry.feature('search');
      expect(h.names.where((n) => n == 'feature_use'), hasLength(3));
    });

    test('feature_snapshot after app_open of sessions 3, 6 and 11', () async {
      final snaps = <int, Map<String, Object>>{};
      for (var n = 1; n <= 12; n++) {
        await h.launch();
        if (h.names.contains('feature_snapshot')) {
          expect(h.names.indexOf('feature_snapshot'),
              h.names.lastIndexOf('app_open') + 1);
          snaps[n] = h.last('feature_snapshot');
        }
        if (n == 2) Telemetry.feature('search');
        if (n == 4) Telemetry.feature('import');
      }
      expect(snaps.keys, [3, 6, 11]);
      expect(snaps[3]!['f_search'], isTrue);
      expect(snaps[3]!['f_import'], isFalse);
      expect(snaps[3]!['features_used'], 1);
      expect(snaps[6]!['f_import'], isTrue);
      expect(snaps[11]!['features_used'], 2);
      expect(snaps[11]!['f_share'], isFalse);
    });

    test('activation once per install, seconds since app_open', () async {
      await h.launch();
      h.advance(const Duration(seconds: 95));
      Telemetry.activation();
      Telemetry.activation();
      expect(h.names.where((n) => n == 'activation'), hasLength(1));
      expect(h.last('activation')['secs'], 95);
      await Telemetry.debugIdle();
      await h.launch();
      Telemetry.activation();
      expect(h.names.where((n) => n == 'activation'), isEmpty);
    });
  });

  group('flows', () {
    test('start and end with result and foreground seconds', () async {
      await h.launch();
      final f = Telemetry.flow('purchase', {'target': 'pro_deck'});
      h.advance(const Duration(seconds: 4));
      Telemetry.appPaused();
      h.advance(const Duration(minutes: 3));
      Telemetry.appResumed();
      h.advance(const Duration(seconds: 2));
      f.end('ok', {'step': 2});
      f.end('error', {'step': 3}); // only the first end counts
      expect(h.last('purchase_start')['target'], 'pro_deck');
      final end = h.last('purchase_end');
      expect(end['result'], 'ok');
      expect(end['secs'], 6);
      expect(end['step'], 2);
      expect(h.names.where((n) => n == 'purchase_end'), hasLength(1));
    });

    test('coming back drops the parked end', () async {
      await h.launch();
      final f = Telemetry.flow('purchase', {'target': 'pro_deck'}, () => {'step': 1});
      Telemetry.appPaused();
      await Telemetry.debugIdle();
      expect(h.store.values['telemetry_pending'], isNotNull);
      Telemetry.appResumed();
      await Telemetry.debugIdle();
      expect(h.store.values['telemetry_pending'], isNull);
      f.end('ok', {'step': 2});
      expect([
        for (final e in h.queued)
          if (e.name == 'purchase_end') e.props['result']
      ], [
        'ok'
      ]);
    });

    test('a process that never comes back reports it on the next launch',
        () async {
      await h.launch();
      final session = Telemetry.debugSessionId;
      Telemetry.flow('purchase', {'target': 'pro_deck'}, () => {'step': 3});
      h.advance(const Duration(seconds: 30));
      Telemetry.appPaused();
      final pausedAt = h.clock;
      await Telemetry.debugIdle();
      h.advance(const Duration(hours: 5));
      await h.launch();
      final end = h.queued.lastWhere((e) => e.name == 'purchase_end');
      expect(end.props['result'], 'background');
      expect(end.props['secs'], 30);
      expect(end.props['step'], 3);
      expect(end.at.isAtSameMomentAs(pausedAt), isTrue);
      expect(end.session, session);
      expect(end.seq, greaterThan(0));
      expect(h.store.values['telemetry_pending'], isNull);
    });

    test('an end without the live props it needs is not parked', () async {
      await h.launch();
      Telemetry.flow('purchase', {'target': 'pro_deck'}); // no step
      Telemetry.appPaused();
      await Telemetry.debugIdle();
      expect(h.store.values['telemetry_pending'], isNull);
    });

    test('quitting ends open flows as background, now', () async {
      await h.launch();
      Telemetry.flow('quiz');
      await Telemetry.appQuitting();
      await Telemetry.debugIdle();
      expect([for (final e in h.sink.sent) e.name],
          ['app_open', 'quiz_start', 'quiz_end', 'session_pause']);
      expect(h.sink.sent[2].props['result'], 'background');
      expect(h.store.values['telemetry_pending'], isNull);
    });

    test('an end in the background replaces the parked one', () async {
      await h.launch();
      final f = Telemetry.flow('quiz');
      Telemetry.appPaused();
      f.end('done');
      await Telemetry.debugIdle();
      expect(h.store.values['telemetry_pending'], isNull);
    });
  });

  group('kids mode', () {
    test('suspended records and sends nothing; resume continues', () async {
      await h.launch();
      Telemetry.screen('home');
      final f = Telemetry.flow('quiz');
      Telemetry.suspend('kids');
      expect(Telemetry.isSuspended, isTrue);
      final before = h.queued.length;
      Telemetry.screen('deck');
      Telemetry.track('menu_ready', {'ms': 1});
      Telemetry.feature('search');
      Telemetry.activation();
      f.end('ok');
      Telemetry.appPaused();
      await Telemetry.flush();
      expect(h.queued.length, before);
      expect(h.sink.sent, isEmpty);
      Telemetry.appResumed();
      Telemetry.resume('kids');
      expect(Telemetry.isSuspended, isFalse);
      Telemetry.screen('settings');
      expect(h.last('screen_view')['prev'], 'none');
      expect(h.names.where((n) => n == 'quiz_end'), isEmpty);
    });

    test('starting suspended: app_open comes when measuring resumes',
        () async {
      await h.launch(suspended: true);
      expect(h.queued, isEmpty);
      Telemetry.resume();
      expect(h.names, ['app_open']);
      expect(h.last('app_open')['start'], 'cold');
    });

    test('several reasons: all must be lifted', () async {
      await h.launch();
      Telemetry.suspend('kids');
      Telemetry.suspend('profile');
      Telemetry.resume('kids');
      expect(Telemetry.isSuspended, isTrue);
      Telemetry.resume('profile');
      expect(Telemetry.isSuspended, isFalse);
    });
  });

  group('lifecycle', () {
    testWidgets('the client follows the app lifecycle', (tester) async {
      Telemetry.resetForTest();
      final sink = FakeSink()..result = SinkResult.retry;
      await tester.runAsync(() => Telemetry.init(
            app: 'test',
            appVersion: kTestVersion,
            dictionary: testDictionary,
            store: MemoryTelemetryStore(),
            lang: () => 'en',
            common: () => {'mode': 'learn'},
            pauseProps: () => {'cards': 0},
            sink: sink,
            startTimer: false,
          ));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(Telemetry.debugQueue.where((e) => e.name == 'session_pause'),
          hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      Telemetry.resetForTest();
    });
  });
}

class _ThrowingSink implements TelemetrySink {
  @override
  Future<SinkResult> send(List<TelemetryEvent> batch) =>
      Future.error(const SocketException('offline'));
}
