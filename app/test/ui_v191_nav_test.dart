import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/myosa_drawer.dart';
import 'package:myosa_app/nav_rail.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) =>
    MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

void main() {
  group('Navigasi bawah (ponsel)', () {
    testWidgets('menampilkan 4 tab utama + Lainnya', (t) async {
      await t.pumpWidget(_wrap(AppBottomNav(
        active: NavTarget.newChat,
        onTap: (_) {},
      )));
      await t.pump(const Duration(milliseconds: 50));

      for (final l in ['Chat', 'Agent', 'Files', 'Phone', 'Lainnya']) {
        expect(find.text(l), findsOneWidget, reason: 'bottom nav harus punya $l');
      }
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tap tab memanggil onTap dengan target benar', (t) async {
      NavTarget? picked;
      await t.pumpWidget(_wrap(AppBottomNav(
        active: NavTarget.newChat,
        onTap: (x) => picked = x,
      )));
      await t.pump(const Duration(milliseconds: 50));

      await t.tap(find.text('Files'));
      await t.pump(const Duration(milliseconds: 60));
      expect(picked, NavTarget.files);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('Lainnya membuka lembar berisi tujuan lain', (t) async {
      NavTarget? picked;
      await t.pumpWidget(_wrap(AppBottomNav(
        active: NavTarget.newChat,
        onTap: (x) => picked = x,
      )));
      await t.pump(const Duration(milliseconds: 50));

      await t.tap(find.text('Lainnya'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.text('VPS Server'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);

      await t.ensureVisible(find.text('Terminal'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Terminal'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 400));
      expect(picked, NavTarget.terminal);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  group('Rail layar lebar', () {
    testWidgets('memuat tujuan utama dan lainnya', (t) async {
      await t.pumpWidget(_wrap(IconRail(
        active: NavTarget.newChat,
        online: true,
        onTap: (_) {},
        onOpenDrawer: () {},
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
