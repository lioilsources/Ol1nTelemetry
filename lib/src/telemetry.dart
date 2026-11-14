import 'dart:async';

import 'package:flutter/foundation.dart';

import 'dictionary.dart';
import 'engine.dart';
import 'event.dart';
import 'platform/stub.dart' if (dart.library.io) 'platform/io.dart' as platform;
import 'sink.dart';
import 'store.dart';

/// Anonymous usage measurement for one app (plan `04-PLAN-analytika`).
///
/// Every method is static, synchronous unless it says otherwise, never
/// throws and never makes the app wait. Before [init], and in a build without
/// `TELEMETRY_KEY` and an `https` `TELEMETRY_HOST`, every call is a no-op.
abstract final class Telemetry {
  static const _key = String.fromEnvironment('TELEMETRY_KEY');
  static const _host = String.fromEnvironment('TELEMETRY_HOST');

  /// `--dart-define=TELEMETRY_DEBUG=true` prints events instead of sending
  /// them (local verification without a key).
  static const debugLog = bool.fromEnvironment('TELEMETRY_DEBUG');

  static TelemetryEngine? _engine;

  /// The sink this build would use for [app]: [LogSink] with
  /// `TELEMETRY_DEBUG`, a protocol v1 `CollectorSink` with a key and an
  /// `https` host, otherwise none. Always none on the web.
  static TelemetrySink? defaultSink(String app) {
    if (kIsWeb) return null;
    if (debugLog) return const LogSink();
    if (_key.isEmpty || _host.isEmpty) return null;
    final uri = Uri.tryParse(_host);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return platform.createCollectorSink(host: uri, app: app, key: _key);
  }

  /// Start measuring. Call once from `main` after
  /// `WidgetsFlutterBinding.ensureInitialized()`; do not await it if you do
  /// not want to (events recorded meanwhile are held briefly). Records
  /// `app_open` (`start: cold`) itself.
  ///
  /// - [app]: the app id in the collector (`apps.yaml` in StoreMetrics).
  /// - [appVersion]: a constant checked against `pubspec.yaml` by a test.
  /// - [lang]: the app's current language, one of `dictionary.languages`.
  /// - [tester]: a tester build (`--dart-define`); see also [setTesterDevice].
  /// - [hadDataBefore]: asked once, on the first launch with measuring; true
  ///   means the app was used before (`days_band: pre`, not a new install).
  /// - [common]: values of the app's own common properties.
  /// - [pauseProps]: values of the app's extra `session_pause` properties.
  /// - [campaign]: asked once, on the first launch; the QR campaign from the
  ///   install referrer. Sent on that first `app_open` only if it matches
  ///   `^[a-z0-9-]{1,24}$`.
  /// - [suspended]: start muted (child profile); see [suspend].
  /// - [sink], [clock], [startTimer], [observeLifecycle]: for tests. A
  ///   [sink] given here replaces [defaultSink].
  static Future<void> init({
    required String app,
    required String appVersion,
    required TelemetryDictionary dictionary,
    required TelemetryStore store,
    required String Function() lang,
    bool tester = false,
    FutureOr<bool> Function()? hadDataBefore,
    Map<String, Object> Function()? common,
    Map<String, Object> Function()? pauseProps,
    FutureOr<String?> Function()? campaign,
    bool suspended = false,
    TelemetrySink? sink,
    DateTime Function()? clock,
    DateTime? launchedAt,
    bool startTimer = true,
    bool observeLifecycle = true,
  }) async {
    if (_engine != null) return;
    assert(appVersion == dictionary.appVersion,
        'telemetry: appVersion differs from the dictionary');
    final e = _engine = TelemetryEngine(
      app: app,
      dictionary: dictionary,
      store: store,
      lang: lang,
      buildTester: tester,
      hadDataBefore: hadDataBefore,
      common: common,
      pauseProps: pauseProps,
      campaign: campaign,
      clock: clock,
    );
    await e.init(
      sink: sink ?? defaultSink(app),
      launchedAt: launchedAt,
      startTimer: startTimer,
      observeLifecycle: observeLifecycle,
      suspended: suspended,
    );
  }

  /// True when this build can send anything at all. Hide the switch in
  /// settings when false.
  static bool get isConfigured {
    final e = _engine;
    if (e != null) return e.hasSink;
    if (kIsWeb) return false;
    return defaultSink('') != null;
  }

  /// Whether measuring is switched on (the switch in settings). On by default.
  static bool get isEnabled => _engine?.enabled ?? true;

  /// Switch measuring on or off. Off wipes the queue in memory and on disk
  /// at once; nothing more leaves the device. Remembered across launches.
  static Future<void> setEnabled(bool on) async {
    await _engine?.setEnabled(on);
  }

  /// Mark this device as a tester's (hidden switch, plan §10.10). Remembered.
  static Future<void> setTesterDevice(bool on) async {
    await _engine?.setTesterDevice(on);
  }

  /// Mute measuring completely for [reason] (child profile, kids mode;
  /// plan §4.14): nothing is recorded or sent until every reason is lifted
  /// with [resume]. The current screen and open flows are forgotten.
  static void suspend([String reason = 'kids']) => _engine?.suspend(reason);

  /// Lift [reason], or every reason when omitted.
  static void resume([String? reason]) => _engine?.resume(reason);

  static bool get isSuspended => _engine?.suspended ?? false;

  /// Record an app event from the dictionary. Anything else is dropped (and
  /// asserts in debug builds). Common properties are added by the client.
  static void track(String event, [Map<String, Object> props = const {}]) =>
      _engine?.track(event, props);

  /// The user now sees [name] (`screen_leave` for the previous screen,
  /// `screen_view` for this one). Apps with routes use
  /// `TelemetryNavigatorObserver`; games report their states by hand.
  static void screen(String name) => _engine?.screen(name);

  /// The user used [feature] (one of `dictionary.features`): `feature_use`
  /// the first time in a session, and remembered for `feature_snapshot`.
  static void feature(String feature) => _engine?.feature(feature);

  /// The first real success on this device (`activation`, once per install).
  static void activation() => _engine?.activation();

  /// The user saw an error of [kind] (`error_shown`).
  static void errorShown(String kind) => _engine?.errorShown(kind);

  /// A tap on something locked, paid or unavailable (`locked_tap`).
  static void lockedTap(String target) => _engine?.lockedTap(target);

  /// Start a flow: `<name>_start` with [props] now, `<name>_end` with
  /// `result` and `secs` at [TelemetryFlow.end]. [live] supplies the end's
  /// extra properties if the app goes to the background mid-flow.
  static TelemetryFlow flow(String name,
          [Map<String, Object> props = const {},
          Map<String, Object> Function()? live]) =>
      _engine?.flow(name, props, live) ?? TelemetryFlow.inactive(name);

  /// Manual lifecycle hooks, for desktop windows (`window_manager`) and the
  /// app's own quit. Mobile apps need none: the client observes
  /// `WidgetsBinding` itself. Repeated calls are harmless.
  static void appPaused() => _engine?.appPaused();
  static void appResumed() => _engine?.appResumed();
  static Future<void> appQuitting() async {
    await _engine?.appQuitting();
  }

  /// Send what is queued now (normally on a 30 s timer and after a pause).
  static Future<void> flush() async {
    await _engine?.flush();
  }

  // ── Tests (also used by package:ol1n_telemetry/testing.dart) ──

  static List<TelemetryEvent> get debugQueue => _engine?.queued ?? const [];

  static String? get debugSessionId => _engine?.sessionId;

  static String? get debugScreen => _engine?.currentScreen;

  /// Wait for pending store writes.
  static Future<void> debugIdle() async {
    await _engine?.idle;
  }

  /// Forget the running client (as if the process ended without a pause).
  static void resetForTest() {
    _engine?.dispose();
    _engine = null;
  }
}
