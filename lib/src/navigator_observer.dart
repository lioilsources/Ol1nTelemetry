import 'package:flutter/widgets.dart';

import 'telemetry.dart';

/// Reports screens from route **names**, mapped to the app's screen enum.
///
/// [routes] maps a route name to a screen: `{'/': 'home', '/deck': 'deck'}`.
/// A key may have `:param` segments (`'/story/:id': 'story'`), so a path
/// with values (`/story/123`) maps without ever leaving the device. A query
/// string is ignored. An unnamed or unmapped route is `other`.
///
/// Only page routes count by default; dialogs, sheets and menus do not
/// change the screen.
///
/// ```dart
/// MaterialApp(navigatorObservers: [TelemetryNavigatorObserver(kScreenRoutes)]);
/// GoRouter(observers: [TelemetryNavigatorObserver(kScreenRoutes)], ...);
/// ```
class TelemetryNavigatorObserver extends NavigatorObserver {
  TelemetryNavigatorObserver(this.routes, {this.pageRoutesOnly = true});

  final Map<String, String> routes;
  final bool pageRoutesOnly;

  static const unknown = 'other';

  /// The screen for [route].
  String screenOf(Route<dynamic> route) => screenOfName(route.settings.name);

  /// The screen for a route name.
  String screenOfName(String? name) {
    if (name == null || name.isEmpty) return unknown;
    final q = name.indexOf('?');
    final path = q < 0 ? name : name.substring(0, q);
    final exact = routes[path];
    if (exact != null) return exact;
    final parts = path.split('/');
    for (final e in routes.entries) {
      if (!e.key.contains(':')) continue;
      final pattern = e.key.split('/');
      if (pattern.length != parts.length) continue;
      var ok = true;
      for (var i = 0; i < parts.length && ok; i++) {
        final p = pattern[i];
        ok = p.startsWith(':') ? parts[i].isNotEmpty : p == parts[i];
      }
      if (ok) return e.value;
    }
    return unknown;
  }

  bool _counts(Route<dynamic>? r) =>
      r != null && (!pageRoutesOnly || r is PageRoute);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) Telemetry.screen(screenOf(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route) && _counts(previousRoute)) {
      Telemetry.screen(screenOf(previousRoute!));
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_counts(newRoute) && newRoute!.isCurrent) {
      Telemetry.screen(screenOf(newRoute));
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route) && _counts(previousRoute) && previousRoute!.isCurrent) {
      Telemetry.screen(screenOf(previousRoute));
    }
  }
}
