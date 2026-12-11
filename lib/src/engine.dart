import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'dictionary.dart';
import 'event.dart';
import 'sink.dart';
import 'store.dart';

/// The measuring state behind the `Telemetry` facade. One per process.
///
/// The rules (plan §4), all enforced here:
/// - No persistent identifier. Each session has a random 128-bit id that
///   lives in memory (and on unsent queued events, until they go).
/// - Cohorts are computed on the device; only bands leave it.
/// - Only what the [TelemetryDictionary] lists goes out.
/// - No sink, nothing at all: no event, no store access, no network.
/// - The app never waits: recording is synchronous; sending runs on a timer
///   and after `session_pause`, with short timeouts; failures are swallowed.
/// - A bounded offline queue, oldest dropped first; an event's time is when
///   it happened.
/// - Off wipes the queue in memory and on disk at once.
class TelemetryEngine with WidgetsBindingObserver {
  TelemetryEngine({
    required this.app,
    required this.dictionary,
    required this.store,
    required this.lang,
    required this.buildTester,
    this.hadDataBefore,
    this.common,
    this.pauseProps,
    this.campaign,
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now;

  static const maxQueue = 500;
  static const batchSize = 50;
  static const maxRounds = 4;
  static const maxEarly = 50;
  static const flushEvery = Duration(seconds: 30);
  static const sendTimeout = Duration(seconds: 12);
  static const quitTimeout = Duration(milliseconds: 1500);

  /// A return after longer than this in the background starts a new session.
  static const sessionGap = Duration(minutes: 30);

  /// Sessions after whose `app_open` a `feature_snapshot` goes out.
  static const snapshotSessions = {3, 6, 11};

  static const kEnabled = 'telemetry_enabled';
  static const kInstallDay = 'telemetry_install_day';
  static const kLegacy = 'telemetry_legacy';
  static const kSessions = 'telemetry_sessions';
  static const kQueue = 'telemetry_queue';
  static const kPending = 'telemetry_pending';
  static const kActivated = 'telemetry_activated';
  static const kFeatures = 'telemetry_features';
  static const kDaysBand = 'telemetry_days_band';
  static const kTesterDevice = 'telemetry_tester_device';
  static const kLastOpenDay = 'telemetry_last_open_day';

  final String app;
  final TelemetryDictionary dictionary;
  final TelemetryStore store;
  final String Function() lang;
  final bool buildTester;
  final FutureOr<bool> Function()? hadDataBefore;
  final Map<String, Object> Function()? common;
  final Map<String, Object> Function()? pauseProps;
  final FutureOr<String?> Function()? campaign;
  final DateTime Function() now;

  TelemetrySink? _sink;
  bool _started = false;
  bool _ready = false;
  bool _enabled = true;
  bool _observing = false;
  bool _disposed = false;
  Timer? _timer;
  bool _flushing = false;
  bool _dirty = false;
  Future<void> _io = Future.value();
  final Set<String> _suspended = {};

  final List<TelemetryEvent> _queue = [];
  final List<TelemetryEvent> _early = [];

  // Session and cohort
  String _session = _newId();
  int _seq = 0;
  int _sessionNumber = 1;
  String _sessionStart = 'cold';
  bool _sessionOpened = false;
  int _installDay = 0;
  bool _installedNow = false;
  bool _legacy = false;
  bool _testerDevice = false;
  bool _activated = false;
  String? _lastDaysBand;
  int? _lastOpenDay;
  String? _campaign;
  final Set<String> _featuresEver = {};
  final Set<String> _featuresSession = {};
  DateTime? _launchedAt;
  DateTime? _openedAt;
  DateTime? _fgSince;
  Duration _active = Duration.zero;
  DateTime? _bgSince;

  // Screen
  String? _screen;
  Duration _screenActive = Duration.zero;
  DateTime? _screenFgSince;
  int _actions = 0;

  // Flows open now, and the ends parked on disk at the last pause.
  final List<TelemetryFlow> _flows = [];
  final Map<TelemetryFlow, TelemetryEvent> _parked = {};

  bool get enabled => _enabled;
  bool get hasSink => _sink != null;
  bool get suspended => _suspended.isNotEmpty;
  bool get tester => buildTester || _testerDevice;
  String get sessionId => _session;
  List<TelemetryEvent> get queued => List.unmodifiable(_queue);
  String? get currentScreen => _screen;

  /// Store writes still in flight.
  Future<void> get idle => _io;

  /// Events can be recorded now (or held until [init] finishes).
  bool get _recording =>
      _started &&
      !_disposed &&
      _enabled &&
      _suspended.isEmpty &&
      !(_ready && _sink == null);

  Future<void> init({
    required TelemetrySink? sink,
    DateTime? launchedAt,
    bool startTimer = true,
    bool observeLifecycle = true,
    bool suspended = false,
  }) async {
    if (_started) return;
    _started = true;
    if (suspended) _suspended.add('init');
    final t = now();
    _launchedAt = launchedAt ?? t;
    _fgSince = t;
    _screenFgSince = t;
    try {
      _sink = sink;
      if (sink == null) {
        _early.clear();
        return;
      }
      _enabled = await store.read(kEnabled) != 'false';
      _testerDevice = await store.read(kTesterDevice) == 'true';

      final today = _day(now());
      final install = int.tryParse(await store.read(kInstallDay) ?? '');
      if (install == null) {
        var legacy = false;
        try {
          legacy = await hadDataBefore?.call() ?? false;
        } catch (_) {}
        _legacy = legacy;
        _installDay = today;
        _installedNow = true;
        await store.write(kInstallDay, '$today');
        await store.write(kLegacy, '$legacy');
      } else {
        _installDay = install;
        _legacy = await store.read(kLegacy) == 'true';
      }
      _sessionNumber = (int.tryParse(await store.read(kSessions) ?? '') ?? 0) + 1;
      await store.write(kSessions, '$_sessionNumber');
      _activated = await store.read(kActivated) == 'true';
      _lastDaysBand = await store.read(kDaysBand);
      _lastOpenDay = int.tryParse(await store.read(kLastOpenDay) ?? '');
      final f = await store.read(kFeatures);
      if (f != null && f.isNotEmpty) {
        _featuresEver.addAll(f.split(',').where(dictionary.features.contains));
      }

      if (_enabled) {
        _queue.addAll(_decode(await store.read(kQueue)));
        _queue.addAll(_decode(await store.read(kPending)));
        _trim();
        _dirty = true;
      }
      await store.remove(kPending);
      if (!_enabled) await store.remove(kQueue);

      if (_installedNow && campaign != null) {
        try {
          final c = await campaign!();
          if (c != null && kTelemetryCampaign.hasMatch(c)) _campaign = c;
        } catch (_) {}
      }

      if (observeLifecycle) {
        try {
          WidgetsBinding.instance.addObserver(this);
          _observing = true;
        } catch (_) {}
      }
      if (startTimer) _timer = Timer.periodic(flushEvery, (_) => flush());
    } catch (_) {
      // Measuring is optional; a broken store just means no statistics.
      _sink = null;
    } finally {
      _ready = true;
      final early = List.of(_early);
      _early.clear();
      if (_sink != null && !_disposed) {
        _openSession(_launchedAt!);
        if (_enabled) early.forEach(_enqueue);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (_observing) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observing = false;
    }
  }

  // ── Switches ──

  Future<void> setEnabled(bool on) async {
    _enabled = on;
    if (!on) {
      _queue.clear();
      _early.clear();
      _parked.clear();
      _flows.clear();
    }
    if (_sink == null && _ready) return;
    _write(kEnabled, '$on');
    if (!on) {
      _remove(kQueue);
      _remove(kPending);
    }
    await _io;
  }

  Future<void> setTesterDevice(bool on) async {
    _testerDevice = on;
    if (_sink == null && _ready) return;
    _write(kTesterDevice, '$on');
    await _io;
  }

  /// Mute everything (child profile, kids mode). While any reason holds,
  /// nothing is recorded and nothing is sent.
  void suspend(String reason) {
    if (_suspended.isEmpty) {
      _screen = null;
      _flows.clear();
      _parked.clear();
      _remove(kPending);
    }
    _suspended.add(reason);
  }

  /// Lift one reason, or all of them. A session that never got its
  /// `app_open` (it began suspended) gets it now.
  void resume([String? reason]) {
    if (_suspended.isEmpty) return;
    if (reason == null) {
      _suspended.clear();
    } else {
      _suspended.remove(reason);
    }
    if (_suspended.isEmpty && _ready && _sink != null && !_sessionOpened) {
      _openSession(now());
    }
  }

  // ── Recording ──

  /// An app event, or a core one when [core] is true (core events do not
  /// count as screen actions).
  void track(String event, Map<String, Object> props, {bool core = false}) {
    if (!_recording) return;
    try {
      final e = TelemetryEvent(event, {...props, ..._context()}, now(), _session, 0);
      if (!_ready) {
        if (_early.length < maxEarly) _early.add(e);
        return;
      }
      _enqueue(e);
      if (!core && dictionary.appEvents.contains(event)) _actions++;
    } on AssertionError {
      rethrow; // debug builds: a dictionary mismatch is a bug, show it
    } catch (_) {}
  }

  void _enqueue(TelemetryEvent raw) {
    final props = {...raw.props, ..._cohort()};
    final ok = dictionary.valid(raw.name, props);
    assert(ok, 'telemetry: ${raw.name} does not match the dictionary: $props');
    if (!ok) return;
    final seq = raw.session == _session ? ++_seq : raw.seq;
    _queue.add(TelemetryEvent(raw.name, props, raw.at, raw.session, seq));
    _trim();
    _dirty = true;
  }

  void _trim() {
    if (_queue.length > maxQueue) {
      _queue.removeRange(0, _queue.length - maxQueue);
    }
  }

  Map<String, Object> _context() {
    Map<String, Object> c = const {};
    try {
      c = common?.call() ?? const {};
    } catch (_) {}
    return {
      ...c,
      'app_version': dictionary.appVersion,
      'platform': _platform(),
      'lang': lang(),
      'tester': tester,
    };
  }

  Map<String, Object> _cohort() => {
        'session_band': TelemetryBands.session(_sessionNumber),
        'days_band': _daysBand(),
        'first_session': _sessionNumber == 1 && !_legacy,
      };

  String _daysBand() =>
      TelemetryBands.daysSince(_day(now()) - _installDay, legacy: _legacy);

  static String _platform() {
    if (kIsWeb) return 'other';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      _ => 'other',
    };
  }

  // ── Session ──

  void _openSession(DateTime at) {
    if (!_enabled || _suspended.isNotEmpty) return;
    _sessionOpened = true;
    _openedAt = at;
    final band = TelemetryBands.session(_sessionNumber);
    final sessionBandFirst = _sessionNumber <= 1 ||
        band != TelemetryBands.session(_sessionNumber - 1);
    final days = _daysBand();
    final daysBandFirst = days != _lastDaysBand;
    if (daysBandFirst) {
      _lastDaysBand = days;
      _write(kDaysBand, days);
    }
    final today = _day(at);
    final last = _lastOpenDay;
    final dayFirst = last == null || last != today;
    final weekFirst = last == null || TelemetryCalendar.week(last) != TelemetryCalendar.week(today);
    final monthFirst = last == null || TelemetryCalendar.month(last) != TelemetryCalendar.month(today);
    if (dayFirst) {
      _lastOpenDay = today;
      _write(kLastOpenDay, '$today');
    }
    final props = <String, Object>{
      'start': _sessionStart,
      'session_band_first': sessionBandFirst,
      'days_band_first': daysBandFirst,
      'day_first': dayFirst,
      'week_first': weekFirst,
      'month_first': monthFirst,
    };
    // Cohort (LIVEOPS D10): once a day, and never for installs that predate
    // measuring, whose real install day is unknown.
    if (dayFirst && !_legacy) {
      props['install_week'] = TelemetryCalendar.week(_installDay);
      props['day_index'] =
          (today - _installDay).clamp(0, kTelemetryMaxDayIndex);
    }
    final c = _campaign;
    if (c != null && _sessionStart == 'cold' && _sessionNumber == 1) {
      props['campaign'] = c;
      _campaign = null;
    }
    try {
      final e = TelemetryEvent('app_open', {...props, ..._context()}, at, _session, 0);
      _enqueue(e);
    } on AssertionError {
      rethrow;
    } catch (_) {}
    if (dictionary.features.isNotEmpty &&
        snapshotSessions.contains(_sessionNumber)) {
      final used = dictionary.features.where(_featuresEver.contains).length;
      track('feature_snapshot', {
        for (final f in dictionary.features) 'f_$f': _featuresEver.contains(f),
        'features_used': used,
      }, core: true);
    }
  }

  /// The app went to the background (or is about to close). Sent at once:
  /// the system may end the process from here.
  void appPaused() => _pause(quitting: false);

  void _pause({required bool quitting}) {
    if (!_started) return;
    if (_bgSince != null) {
      if (quitting) _releaseParked();
      return;
    }
    final t = now();
    _bgSince = t;
    if (_fgSince != null) _active += t.difference(_fgSince!);
    _fgSince = null;
    if (_screenFgSince != null) _screenActive += t.difference(_screenFgSince!);
    _screenFgSince = null;
    for (final f in _flows) {
      f._pause(t);
    }
    if (!_recording || !_ready) return;

    _parkFlows();
    if (quitting) _releaseParked();
    Map<String, Object> extra = const {};
    try {
      extra = pauseProps?.call() ?? const {};
    } catch (_) {}
    track('session_pause', {
      ...extra,
      'active_secs': _active.inSeconds.clamp(0, 86400),
      'screen': _screen ?? 'none',
      'screen_secs': _screenActive.inSeconds.clamp(0, 86400),
    }, core: true);
    _persist();
    if (!quitting) unawaited(flush());
  }

  /// The process is ending: parked flow ends go out now, not next launch.
  void _releaseParked() {
    if (_parked.isNotEmpty) {
      if (_enabled) {
        _queue.addAll(_parked.values);
        _trim();
        _dirty = true;
      }
      _parked.clear();
      _remove(kPending);
    }
    _flows.clear();
  }

  /// Back in the foreground. After [sessionGap] this is a new session.
  void appResumed() {
    final bg = _bgSince;
    if (bg == null) return;
    _bgSince = null;
    final t = now();
    _fgSince = t;
    _screenFgSince = t;
    for (final f in _flows) {
      f._resume(t);
    }
    if (_ready && _sink == null) return;
    if (_parked.isNotEmpty) {
      _parked.clear();
      _remove(kPending);
    }
    if (t.difference(bg) > sessionGap) {
      _session = _newId();
      _seq = 0;
      _sessionNumber++;
      _sessionStart = 'resume';
      _sessionOpened = false;
      _active = Duration.zero;
      _featuresSession.clear();
      _write(kSessions, '$_sessionNumber');
      if (_suspended.isNotEmpty || !_enabled) return;
      _openSession(t);
      final s = _screen;
      if (s != null) {
        _screenActive = Duration.zero;
        _actions = 0;
        track('screen_view', {'screen': s, 'prev': 'none'}, core: true);
      }
    }
  }

  /// The app is closing (desktop window, quit from the app's own menu): say
  /// goodbye, end open flows as `background`, give the queue a brief,
  /// bounded chance to go.
  Future<void> appQuitting() async {
    _pause(quitting: true);
    _persist();
    try {
      await flush().timeout(quitTimeout);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        appResumed();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        appPaused();
      case AppLifecycleState.inactive:
        break;
    }
  }

  // ── Screens ──

  void screen(String name) {
    if (!_recording || name == _screen) return;
    final t = now();
    final prev = _screen;
    if (prev != null) {
      track('screen_leave', {
        'screen': prev,
        'secs': _screenSecs(t),
        'actions': _actions.clamp(0, 100000),
      }, core: true);
    }
    _screen = name;
    _screenActive = Duration.zero;
    _screenFgSince = _bgSince == null ? t : null;
    _actions = 0;
    track('screen_view', {'screen': name, 'prev': prev ?? 'none'}, core: true);
  }

  int _screenSecs(DateTime t) {
    var d = _screenActive;
    if (_screenFgSince != null) d += t.difference(_screenFgSince!);
    return d.inSeconds.clamp(0, 86400);
  }

  // ── Core helpers ──

  void feature(String name) {
    if (!_recording) return;
    assert(dictionary.features.contains(name),
        'telemetry: feature "$name" is not in the dictionary');
    if (!dictionary.features.contains(name)) return;
    _actions++;
    if (_featuresSession.add(name)) {
      track('feature_use', {'feature': name}, core: true);
    }
    if (_featuresEver.add(name) && _ready && _sink != null) {
      _write(kFeatures, _featuresEver.join(','));
    }
  }

  void activation() {
    if (!_recording || _activated) return;
    _activated = true;
    if (_ready && _sink != null) _write(kActivated, 'true');
    final secs = now().difference(_openedAt ?? _launchedAt ?? now()).inSeconds;
    track('activation', {'secs': secs.clamp(0, 86400)}, core: true);
  }

  void errorShown(String kind) => track(
      'error_shown', {'kind': kind, 'screen': _screen ?? 'none'},
      core: true);

  void lockedTap(String target) {
    if (!_recording) return;
    _actions++;
    track('locked_tap', {'target': target}, core: true);
  }

  // ── Flows ──

  TelemetryFlow flow(String name, Map<String, Object> props,
      Map<String, Object> Function()? live) {
    if (!_recording) return TelemetryFlow.inactive(name);
    final f = TelemetryFlow._(this, name, now(), live);
    _flows.add(f);
    track('${name}_start', props);
    return f;
  }

  void _endFlow(TelemetryFlow f, String result, Map<String, Object> props) {
    _flows.remove(f);
    if (_parked.remove(f) != null) _savePending();
    track('${f.name}_end', {
      'secs': f.secs(now()),
      ...props,
      'result': result,
    });
    if (_bgSince != null) _persist();
  }

  void _parkFlows() {
    _parked.clear();
    final t = now();
    for (final f in _flows) {
      Map<String, Object> live = const {};
      try {
        live = f.live?.call() ?? const {};
      } catch (_) {}
      final props = <String, Object>{
        'secs': f.secs(t),
        ...live,
        'result': 'background',
        ..._context(),
        ..._cohort(),
      };
      final name = '${f.name}_end';
      if (!dictionary.valid(name, props)) continue;
      _parked[f] = TelemetryEvent(name, props, t, _session, ++_seq);
    }
    _savePending();
  }

  void _savePending() {
    if (_parked.isEmpty) {
      _remove(kPending);
    } else {
      _write(kPending, jsonEncode([for (final e in _parked.values) e.toJson()]));
    }
  }

  // ── Sending ──

  /// Send what is queued, a few batches at most. Never throws.
  Future<void> flush() async {
    final sink = _sink;
    if (_flushing || !_ready || !_enabled || sink == null) return;
    if (_suspended.isNotEmpty) return;
    _flushing = true;
    try {
      for (var round = 0; round < maxRounds && _queue.isNotEmpty; round++) {
        final batch = _queue.take(batchSize).toList();
        final r = await sink
            .send(batch)
            .timeout(sendTimeout, onTimeout: () => SinkResult.retry)
            .catchError((Object _) => SinkResult.retry);
        if (!_enabled) break; // switched off mid-flight: already wiped
        if (r == SinkResult.retry) break;
        final sent = batch.toSet();
        _queue.removeWhere(sent.contains);
        _dirty = true;
      }
    } catch (_) {
    } finally {
      _flushing = false;
      _persist();
    }
  }

  void _persist() {
    if (_sink == null || !_dirty) return;
    _dirty = false;
    if (!_enabled || _queue.isEmpty) {
      _remove(kQueue);
    } else {
      _write(kQueue, jsonEncode([for (final e in _queue) e.toJson()]));
    }
  }

  void _write(String key, String value) {
    if (_sink == null) return;
    _io = _io.then((_) => store.write(key, value)).catchError((Object _) {});
  }

  void _remove(String key) {
    if (_sink == null) return;
    _io = _io.then((_) => store.remove(key)).catchError((Object _) {});
  }

  List<TelemetryEvent> _decode(String? s) {
    if (s == null) return const [];
    try {
      final out = <TelemetryEvent>[];
      for (final m in jsonDecode(s) as List) {
        final e = TelemetryEvent.fromJson(Map<String, dynamic>.from(m as Map));
        if (e != null && dictionary.valid(e.name, e.props)) out.add(e);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  static int _day(DateTime t) => TelemetryCalendar.day(t);

  static String _newId() {
    final r = Random.secure();
    return [for (var i = 0; i < 16; i++) r.nextInt(256)]
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}

/// A flow in progress (plan §6.3): `<name>_start` went out; [end] sends
/// `<name>_end` with `result` and `secs` (foreground seconds since start).
///
/// If the app goes to the background while the flow is open, its end is
/// parked on disk with `result: background`. Coming back drops it; if the
/// process never comes back, the next launch sends it with its original
/// time and session.
class TelemetryFlow {
  TelemetryFlow._(this._engine, this.name, DateTime t, this.live)
      : _fgSince = t;

  /// A flow that records nothing (no client, measuring off or muted).
  TelemetryFlow.inactive(this.name)
      : _engine = null,
        live = null,
        _ended = true;

  final TelemetryEngine? _engine;
  final String name;

  /// Extra end properties for an end the client has to write itself (the
  /// app went to the background mid-flow).
  final Map<String, Object> Function()? live;

  Duration _active = Duration.zero;
  DateTime? _fgSince;
  bool _ended = false;

  bool get ended => _ended;

  int secs(DateTime t) {
    var d = _active;
    if (_fgSince != null) d += t.difference(_fgSince!);
    return d.inSeconds.clamp(0, 86400);
  }

  void _pause(DateTime t) {
    if (_fgSince != null) _active += t.difference(_fgSince!);
    _fgSince = null;
  }

  void _resume(DateTime t) => _fgSince ??= t;

  /// End the flow. Only the first call counts. [props] may override `secs`.
  void end(String result, [Map<String, Object> props = const {}]) {
    if (_ended) return;
    _ended = true;
    _engine?._endFlow(this, result, props);
  }
}
