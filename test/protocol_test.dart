import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';

/// Protocol v1 (`docs/protocol.md`): the client's wire format and response
/// handling, and the sample batches in `testdata/` that the collector
/// copies into its own tests.

class _RealHttp extends HttpOverrides {}

const _session = '3f2a9c0e5b7d41e8a6c2f09b1d4e7a53';

void main() {
  group('envelope', () {
    test('matches testdata/valid.json byte for byte in meaning', () {
      final file = jsonDecode(File('testdata/valid.json').readAsStringSync())
          as Map<String, dynamic>;
      final events = [
        for (final e in file['events'] as List)
          TelemetryEvent.fromJson(Map<String, dynamic>.from(e as Map))!,
      ];
      final again = jsonDecode(
          jsonEncode(CollectorProtocol.envelope('lexify', events)));
      expect(again, file);
    });

    test('an event goes out as {n, t, s, i, p} in UTC', () {
      final e = TelemetryEvent('screen_view', const {'screen': 'home'},
          DateTime.utc(2026, 11, 14, 10), _session, 7);
      expect(e.toJson(), {
        'n': 'screen_view',
        't': '2026-11-14T10:00:00.000Z',
        's': _session,
        'i': 7,
        'p': {'screen': 'home'},
      });
    });

    test('endpoint keeps a path prefix', () {
      expect(CollectorProtocol.endpoint(Uri.parse('https://t.example')),
          Uri.parse('https://t.example/v1/batch'));
      expect(CollectorProtocol.endpoint(Uri.parse('https://x.example/tel/')),
          Uri.parse('https://x.example/tel/v1/batch'));
    });

    test('responses', () {
      expect(CollectorProtocol.resultFor(204), SinkResult.sent);
      expect(CollectorProtocol.resultFor(200), SinkResult.sent);
      for (final c in [400, 401, 403, 404, 413]) {
        expect(CollectorProtocol.resultFor(c), SinkResult.drop, reason: '$c');
      }
      for (final c in [408, 429, 500, 502, 503]) {
        expect(CollectorProtocol.resultFor(c), SinkResult.retry, reason: '$c');
      }
    });
  });

  group('CollectorSink', () {
    test('posts v1 with the key header; maps the responses', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final bodies = <Map<String, dynamic>>[];
        final keys = <String?>[];
        var status = 204;
        server.listen((req) async {
          expect(req.method, 'POST');
          expect(req.uri.path, '/v1/batch');
          expect(req.headers.contentType?.mimeType, 'application/json');
          keys.add(req.headers.value(CollectorProtocol.keyHeader));
          bodies.add(jsonDecode(await utf8.decodeStream(req))
              as Map<String, dynamic>);
          req.response.statusCode = status;
          await req.response.close();
        });
        final s = CollectorSink(
            host: Uri.parse('http://127.0.0.1:${server.port}'), // devconv:allow-ip
            app: 'lexify',
            key: 'k1');
        final e = TelemetryEvent('activation', const {'secs': 5},
            DateTime.utc(2026, 11, 14, 12), _session, 3);
        expect(await s.send([e]), SinkResult.sent);
        expect(keys.single, 'k1');
        expect(bodies.single, {
          'v': 1,
          'app': 'lexify',
          'events': [
            {
              'n': 'activation',
              't': '2026-11-14T12:00:00.000Z',
              's': _session,
              'i': 3,
              'p': {'secs': 5},
            }
          ],
        });
        expect(await s.send(const []), SinkResult.sent);
        expect(bodies, hasLength(1));

        for (final (code, want) in [
          (400, SinkResult.drop),
          (401, SinkResult.drop),
          (413, SinkResult.drop),
          (408, SinkResult.retry),
          (429, SinkResult.retry),
          (503, SinkResult.retry),
        ]) {
          status = code;
          expect(await s.send([e]), want, reason: '$code');
        }

        status = 204;
        bodies.clear();
        final many = [
          for (var i = 1; i <= 150; i++)
            TelemetryEvent('activation', const {'secs': 5},
                DateTime.utc(2026, 11, 14, 12), _session, i),
        ];
        expect(await s.send(many), SinkResult.sent);
        expect([for (final b in bodies) (b['events'] as List).length],
            [75, 75]);
        for (final b in bodies) {
          expect(utf8.encode(jsonEncode(b)).length,
              lessThanOrEqualTo(CollectorProtocol.maxBodyBytes));
        }

        await server.close(force: true);
        expect(await s.send([e]), SinkResult.retry); // nobody listening
      }, _RealHttp());
    });
  });

  group('testdata', () {
    final cases = (jsonDecode(File('testdata/cases.json').readAsStringSync())
        as Map<String, dynamic>)['cases'] as List;

    test('every file has a case and every case a file', () {
      final files = {
        for (final f in Directory('testdata').listSync())
          if (f.path.endsWith('.json') && !f.path.endsWith('cases.json'))
            f.uri.pathSegments.last,
      };
      expect({for (final c in cases) (c as Map)['file']}, files);
    });

    for (final c in cases.cast<Map<String, dynamic>>()) {
      test('${c['file']} → ${c['status']}', () {
        final body = File('testdata/${c['file']}').readAsStringSync();
        final r = _ReferenceCollector.check(body);
        expect(r.status, c['status']);
        if (r.status == 204) {
          expect(r.stored, c['stored']);
          expect(r.rejected, c['rejected']);
          expect(r.duplicates, c['duplicates']);
        }
      });
    }

    test('what the client sends passes the reference collector', () {
      final events = [
        for (var i = 1; i <= 3; i++)
          TelemetryEvent(
              'screen_view',
              const {
                'screen': 'home',
                'prev': 'none',
                'app_version': '2.3.4',
                'first_session': true,
                'active_secs': 61,
              },
              DateTime.utc(2026, 11, 14, 12),
              _session,
              i),
      ];
      final r = _ReferenceCollector.check(
          jsonEncode(CollectorProtocol.envelope('lexify', events)));
      expect((r.status, r.stored, r.rejected), (204, 3, 0));
    });
  });
}

/// The rules of `docs/protocol.md`, written down as code so the sample
/// files and the spec cannot drift apart. Time rules (future → receive
/// time, older than 30 days → dropped) depend on the clock and are not
/// covered by static files.
class _ReferenceCollector {
  final int status;
  final int stored, rejected, duplicates;
  const _ReferenceCollector(this.status,
      [this.stored = 0, this.rejected = 0, this.duplicates = 0]);

  static final _app = RegExp(r'^[a-z][a-z0-9-]{1,31}$');
  static final _session = RegExp(r'^[0-9a-f]{32}$');

  static _ReferenceCollector check(String body) {
    if (utf8.encode(body).length > CollectorProtocol.maxBodyBytes) {
      return const _ReferenceCollector(413);
    }
    final Object? j;
    try {
      j = jsonDecode(body);
    } catch (_) {
      return const _ReferenceCollector(400);
    }
    if (j is! Map) return const _ReferenceCollector(400);
    final events = j['events'];
    final app = j['app'];
    if (j['v'] != 1 ||
        app is! String ||
        !_app.hasMatch(app) ||
        events is! List ||
        events.isEmpty ||
        events.length > CollectorProtocol.maxEvents) {
      return const _ReferenceCollector(400);
    }
    var stored = 0, rejected = 0, dup = 0;
    final seen = <String>{};
    for (final e in events) {
      if (!_event(e)) {
        rejected++;
        continue;
      }
      final i = (e as Map)['i'];
      if (i != null && !seen.add('${e['s']}/$i')) {
        dup++;
        continue;
      }
      stored++;
    }
    return _ReferenceCollector(204, stored, rejected, dup);
  }

  static bool _event(Object? e) {
    if (e is! Map) return false;
    final n = e['n'], t = e['t'], s = e['s'], i = e['i'], p = e['p'];
    if (n is! String || !kTelemetryEventName.hasMatch(n)) return false;
    if (t is! String || DateTime.tryParse(t) == null) return false;
    if (s is! String || !_session.hasMatch(s)) return false;
    if (i != null && (i is! int || i < 1)) return false;
    if (p is! Map || p.length > kTelemetryMaxProps) return false;
    for (final MapEntry(:key, :value) in p.entries) {
      if (key is! String || !kTelemetryPropName.hasMatch(key)) return false;
      final ok = switch (value) {
        bool() => true,
        int() => value >= 0 && value <= kTelemetryMaxInt,
        String() => kTelemetryToken.hasMatch(value),
        _ => false,
      };
      if (!ok) return false;
    }
    return true;
  }
}
