import 'package:flutter/foundation.dart';

import 'event.dart';

enum SinkResult {
  /// Accepted; drop from the queue.
  sent,

  /// Try again later (offline, timeout, throttled, server error).
  retry,

  /// Rejected for good (bad request, bad key, too large); drop so it cannot
  /// jam the queue.
  drop,
}

/// Where events go. Swapping the collector means writing one of these.
abstract interface class TelemetrySink {
  Future<SinkResult> send(List<TelemetryEvent> batch);
}

/// `--dart-define=TELEMETRY_DEBUG=true`: print instead of send.
class LogSink implements TelemetrySink {
  const LogSink();

  @override
  Future<SinkResult> send(List<TelemetryEvent> batch) async {
    for (final e in batch) {
      debugPrint('telemetry ${e.at.toUtc().toIso8601String()} '
          's=${e.session.substring(0, 8)} i=${e.seq} ${e.name} ${e.props}');
    }
    return SinkResult.sent;
  }
}

/// Protocol v1 (`docs/protocol.md`), independent of the transport.
abstract final class CollectorProtocol {
  static const version = 1;
  static const path = '/v1/batch';
  static const keyHeader = 'X-Telemetry-Key';

  /// Request body limit.
  static const maxBodyBytes = 64 * 1024;

  /// Events per request.
  static const maxEvents = 100;

  /// `{TELEMETRY_HOST}/v1/batch`, keeping any path prefix of the host.
  static Uri endpoint(Uri host) {
    var p = host.path;
    while (p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return Uri(
      scheme: host.scheme,
      host: host.host,
      port: host.hasPort ? host.port : null,
      path: '$p$path',
    );
  }

  /// `{"v":1,"app":...,"events":[...]}`.
  static Map<String, Object> envelope(String app, List<TelemetryEvent> batch) =>
      {
        'v': version,
        'app': app,
        'events': [for (final e in batch) e.toJson()],
      };

  /// How the client treats a response status.
  static SinkResult resultFor(int status) {
    if (status >= 200 && status < 300) return SinkResult.sent;
    if (status == 408 || status == 429 || status >= 500) {
      return SinkResult.retry;
    }
    return SinkResult.drop;
  }
}
