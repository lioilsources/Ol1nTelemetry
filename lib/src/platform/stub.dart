// Web (no dart:io): everything is empty. No sink is ever built, so nothing is
// recorded, stored or sent.

import '../event.dart';
import '../sink.dart';
import '../store.dart';

TelemetrySink? createCollectorSink(
        {required Uri host, required String app, required String key}) =>
    null;

/// Web stand-in: sends nothing.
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
  Future<SinkResult> send(List<TelemetryEvent> batch) async => SinkResult.drop;
}

/// Web stand-in: keeps nothing.
class FileTelemetryStore implements TelemetryStore {
  final String directory;
  const FileTelemetryStore(this.directory);

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> remove(String key) async {}
}
