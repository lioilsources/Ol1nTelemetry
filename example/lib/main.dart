// Flutter 3.47+ deprecates material.dart in favour of package:material_ui;
// the example keeps it so it runs on the 3.41 floor as well.
// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ol1n_telemetry/ol1n_telemetry.dart';

import 'telemetry_dictionary.dart';

/// Run with `--dart-define=TELEMETRY_DEBUG=true` to see the session printed
/// instead of sent. Without it, and without TELEMETRY_KEY/TELEMETRY_HOST,
/// nothing is recorded at all.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(Telemetry.init(
    app: 'example',
    appVersion: kAppVersion,
    dictionary: exampleDictionary,
    store: FileTelemetryStore(
        '${Directory.systemTemp.path}${Platform.pathSeparator}ol1n_telemetry_example'),
    lang: () => 'en',
    common: () => {'theme': 'light'},
    hadDataBefore: () => false,
  ));
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ol1n_telemetry',
        navigatorObservers: [TelemetryNavigatorObserver(kScreenRoutes)],
        initialRoute: '/',
        onGenerateRoute: (s) => MaterialPageRoute<void>(
          settings: s,
          builder: (_) => switch (s.name) {
            '/cards' => const CardsPage(),
            '/settings' => const SettingsPage(),
            _ => const HomePage(),
          },
        ),
      );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Home'), actions: [
          IconButton(
            key: const Key('settings'),
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
        ]),
        body: ListView(children: [
          ListTile(
            key: const Key('cards'),
            title: const Text('Cards'),
            onTap: () => Navigator.pushNamed(context, '/cards'),
          ),
          ListTile(
            key: const Key('search'),
            title: const Text('Search'),
            onTap: () => Telemetry.feature('search'),
          ),
          ListTile(
            key: const Key('pro'),
            title: const Text('Pro pack (locked)'),
            onTap: () => Telemetry.lockedTap('pro_pack'),
          ),
        ]),
      );
}

class CardsPage extends StatelessWidget {
  const CardsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Cards')),
        body: ListView(children: [
          ListTile(
            key: const Key('rate'),
            title: const Text('Rate: good'),
            onTap: () {
              Telemetry.track('card_rate', {'grade': 'good'});
              Telemetry.activation();
            },
          ),
          ListTile(
            key: const Key('export'),
            title: const Text('Export'),
            onTap: () async {
              final f = Telemetry.flow('export');
              await Future<void>.delayed(const Duration(milliseconds: 10));
              f.end('ok', {'cards': 12});
            },
          ),
        ]),
      );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(children: [
          // A build without a key cannot send anything: hide the switch.
          if (Telemetry.isConfigured)
            SwitchListTile(
              key: const Key('stats'),
              title: const Text('Anonymous statistics'),
              value: Telemetry.isEnabled,
              onChanged: (on) async {
                await Telemetry.setEnabled(on);
                setState(() {});
              },
            ),
        ]),
      );
}
