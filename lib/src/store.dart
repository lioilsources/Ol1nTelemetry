/// Where the client keeps its few local values: the switch, the cohort
/// counters and the offline queue. All keys start with `telemetry_` and all
/// values are strings.
///
/// The package ships [MemoryTelemetryStore] and `FileTelemetryStore`
/// (`dart:io`, a directory the app chooses). An adapter over
/// `SharedPreferences`, Hive or anything else is a few lines in the app
/// (README "Úložiště"), so the package carries no foreign dependency.
///
/// Implementations may throw; the client swallows every failure.
abstract interface class TelemetryStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// Keeps everything in memory. For tests, and for apps that do not want a
/// queue across launches.
class MemoryTelemetryStore implements TelemetryStore {
  MemoryTelemetryStore([Map<String, String>? initial])
      : values = {...?initial};

  final Map<String, String> values;

  /// Reads, writes and removes so far (a silent build makes none).
  int operations = 0;

  @override
  Future<String?> read(String key) async {
    operations++;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    operations++;
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    operations++;
    values.remove(key);
  }
}
