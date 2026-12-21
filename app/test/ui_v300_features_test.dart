import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/features_v300.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v3.0.0 fitur baru (10)', () {
    test('versi aplikasi 4.0.0 build 23', () {
      expect(AppVersion.name, '4.0.0');
      expect(AppVersion.build, 23);
      expect(AppVersion.label, '4.0.0 (23)');
    });

    testWidgets('FeaturesScreen punya 10 tab fitur baru', (t) async {
      await t.pumpWidget(_wrap(const FeaturesScreen()));
      await t.pump(const Duration(milliseconds: 50));
      for (final tab in [
        'MCP', 'Persona', 'Memori', 'Jadwal', 'Webhook',
        'Cari', 'Statistik', 'Backup', 'Vault', 'Izin',
      ]) {
        expect(find.text(tab), findsOneWidget, reason: 'tab $tab hilang');
      }
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('FeaturesScreen bisa digulir tanpa overflow', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(_wrap(const FeaturesScreen()));
      await t.pump(const Duration(milliseconds: 50));
      await t.drag(find.byType(TabBar), const Offset(-400, 0));
      await t.pump(const Duration(milliseconds: 50));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
