import 'dart:convert';
import 'dart:io';

import '../dictionary.dart';
import '../event.dart';
import '../sink.dart';
import '../store.dart';

/// Builds the protocol v1 sink for this platform.
TelemetrySink? createCollectorSink(
        {required Uri host, required String app, required String key}) =>
    CollectorSink(host: host, app: app, key: key);

/// Protocol v1 over `dart:io` (`docs/protocol.md`): `POST {host}/v1/batch`,
/// header `X-Telemetry-Key`, body `{"v":1,"app":...,"events":[...]}`.
///
/// A batch over [CollectorProtocol.maxEvents] or
/// [CollectorProtocol.maxBodyBytes] is split. If any part has to be retried
/// the whole batch is retried; the collector drops the parts it already has
/// by `(s, i)`.
class CollectorSink implements TelemetrySink {
  final Uri host;
  final String app;
  final String key;
  final Duration timeout;
  final Duration connectTimeout;

  const CollectorSink({
    required this.host,
    required this.app,
    required this.key,
    this.timeout = const Duration(seconds: 8),
    this.connectTimeout = const Duration(seconds: 5),
  });

  Uri get endpoint => CollectorProtocol.endpoint(host);

  @override
  Future<SinkResult> send(List<TelemetryEvent> batch) async {
    if (batch.isEmpty) return SinkResult.sent;
    final client = HttpClient()
      ..connectionTimeout = connectTimeout
      ..userAgent = 'ol1n_telemetry/$kOl1nTelemetryVersion';
    try {
      return await _send(client, batch);
    } finally {
      client.close(force: true);
    }
  }

  Future<SinkResult> _send(HttpClient client, List<TelemetryEvent> batch) async {
    final body =
        utf8.encode(jsonEncode(CollectorProtocol.envelope(app, batch)));
    final tooBig = body.length > CollectorProtocol.maxBodyBytes ||
        batch.length > CollectorProtocol.maxEvents;
    if (tooBig) {
      if (batch.length == 1) return SinkResult.drop;
      final half = batch.length ~/ 2;
      final a = await _send(client, batch.sublist(0, half));
      if (a == SinkResult.retry) return a;
      final b = await _send(client, batch.sublist(half));
      return b == SinkResult.retry ? b : SinkResult.sent;
    }
    try {
      final req = await client.postUrl(endpoint).timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.headers.set(CollectorProtocol.keyHeader, key);
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(timeout);
      await res.drain<void>().timeout(timeout);
      return CollectorProtocol.resultFor(res.statusCode);
    } catch (_) {
      return SinkResult.retry;
    }
  }
}

/// Files in a directory the app chooses, one per key, written atomically
/// (temporary file, then rename). The directory is created on first write.
///
/// Typically `FileTelemetryStore('${(await getApplicationSupportDirectory()).path}/telemetry')`.
class FileTelemetryStore implements TelemetryStore {
  final String directory;
  const FileTelemetryStore(this.directory);

  File _file(String key) {
    if (!RegExp(r'^[a-z0-9_]+$').hasMatch(key)) {
      throw ArgumentError.value(key, 'key');
    }
    return File('$directory${Platform.pathSeparator}$key');
  }

  @override
  Future<String?> read(String key) async {
    final f = _file(key);
    if (!await f.exists()) return null;
    return f.readAsString();
  }

  @override
  Future<void> write(String key, String value) async {
    await Directory(directory).create(recursive: true);
    final f = _file(key);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> remove(String key) async {
    final f = _file(key);
    if (await f.exists()) await f.delete();
  }
}
