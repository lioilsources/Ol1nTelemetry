import 'package:flutter/foundation.dart';

/// One recorded event: name, dictionary properties, creation time, the
/// in-memory id of the session it belongs to and its order in that session.
@immutable
class TelemetryEvent {
  final String name;
  final Map<String, Object> props;
  final DateTime at;
  final String session;

  /// Order in the session, from 1 (`i` in protocol v1). The collector drops
  /// a repeated `(session, i)`, so a batch sent twice is stored once.
  final int seq;

  const TelemetryEvent(this.name, this.props, this.at, this.session, this.seq);

  /// The wire and queue shape: `{n, t, s, i, p}`.
  Map<String, Object> toJson() => {
        'n': name,
        't': at.toUtc().toIso8601String(),
        's': session,
        'i': seq,
        'p': props,
      };

  static TelemetryEvent? fromJson(Map<String, dynamic> j) {
    final at = DateTime.tryParse(j['t'] as String? ?? '');
    final n = j['n'], s = j['s'], p = j['p'], i = j['i'];
    if (at == null || n is! String || s is! String || p is! Map) return null;
    return TelemetryEvent(
        n, Map<String, Object>.from(p), at, s, i is int ? i : 0);
  }

  @override
  String toString() => 'TelemetryEvent($name #$seq $props)';
}
