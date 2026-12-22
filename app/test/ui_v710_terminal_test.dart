import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/terminal_screen.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v7.1.0 Terminal Engine & Native Bridge', () {
    test('versi aplikasi 8.1.0 build 39', () {
      expect(AppVersion.name, '8.1.0');
      expect(AppVersion.build, 39);
    });

    testWidgets('terminal punya pemilih lingkungan VPS ini / Remote', (t) async {
      await t.pumpWidget(_wrap(TerminalScreen(
        getSessionId: () => 'default',
        onWorkdirChanged: (_) {},
      )));
      await t.pump(const Duration(milliseconds: 40));
      expect(find.byKey(const ValueKey('terminal-env-local')), findsOneWidget);
      expect(find.byKey(const ValueKey('terminal-env-remote')), findsOneWidget);
      expect(find.text('VPS ini'), findsOneWidget);
      // pilih remote -> muncul kolom nama host
      await t.tap(find.byKey(const ValueKey('terminal-env-remote')));
      await t.pump(const Duration(milliseconds: 40));
      expect(find.byKey(const ValueKey('terminal-host')), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
