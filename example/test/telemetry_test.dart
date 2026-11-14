// The checks every app copies (README "Testovací sada"): dictionary ↔ doc,
// no free text, version constant ↔ pubspec, no key → no network, off →
// nothing, literal event names.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ol1n_telemetry/testing.dart';
import 'package:ol1n_telemetry_example/telemetry_dictionary.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('docs/telemetry.md lists exactly the dictionary', () {
    expect(
        telemetryDocProblems(exampleDictionary,
            File('docs/telemetry.md').readAsStringSync()),
        isEmpty);
  });

  test('no property is free text', () {
    expect(telemetryDictionaryProblems(exampleDictionary), isEmpty);
  });

  test('app version matches pubspec.yaml', () {
    expect(
        telemetryVersionProblems(
            kAppVersion, File('pubspec.yaml').readAsStringSync()),
        isEmpty);
  });

  test('the code sends only dictionary events, and every one of them', () {
    expect(telemetryTrackCallProblems(exampleDictionary), isEmpty);
  });

  test('no key, no network', () async {
    expect(await telemetryNoKeyProblems(exampleDictionary), isEmpty);
  }, skip: const bool.fromEnvironment('TELEMETRY_DEBUG'));

  test('off means nothing', () async {
    expect(await telemetryOffProblems(exampleDictionary), isEmpty);
  });
}
