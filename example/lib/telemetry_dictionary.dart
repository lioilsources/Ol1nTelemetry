import 'package:ol1n_telemetry/ol1n_telemetry.dart';

/// The app version this build reports; `test/telemetry_test.dart` keeps it
/// equal to `version:` in `pubspec.yaml`.
const kAppVersion = '1.0.0';

/// Route name → screen. Unmapped routes report `other`.
const kScreenRoutes = {
  '/': 'home',
  '/cards': 'cards',
  '/cards/:id': 'card',
  '/settings': 'settings',
};

/// The one event dictionary of this app, mirrored in `docs/telemetry.md`.
final exampleDictionary = TelemetryDictionary(
  appVersion: kAppVersion,
  languages: {'en', 'cs'},
  screens: kScreenRoutes.values.toSet(),
  features: {'search', 'shuffle'},
  errorKinds: {'load'},
  lockedTargets: {'pro_pack'},
  common: {
    'theme': const EnumProp({'light', 'dark'}),
  },
  events: {
    'card_rate': {
      'grade': const EnumProp({'again', 'good', 'easy'}),
    },
    ...TelemetryDictionary.flow('export',
        end: {'cards': const IntProp(10000)}),
  },
);
