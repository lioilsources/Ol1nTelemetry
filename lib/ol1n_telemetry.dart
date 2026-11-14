/// Anonymous, dictionary-checked usage measurement for ol1n apps.
///
/// See README.md for setup, `docs/protocol.md` for the wire format.
library;

export 'src/dictionary.dart';
export 'src/engine.dart' show TelemetryFlow;
export 'src/event.dart';
export 'src/navigator_observer.dart';
export 'src/platform/stub.dart'
    if (dart.library.io) 'src/platform/io.dart'
    show CollectorSink, FileTelemetryStore;
export 'src/sink.dart';
export 'src/store.dart';
export 'src/telemetry.dart';
