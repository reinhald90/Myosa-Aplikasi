import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/markdown_view.dart';
import 'package:myosa_app/myosa_drawer.dart';
import 'package:myosa_app/nav_rail.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('IconRail (rail navigasi v1.5.1)', () {
    testWidgets('menampilkan 5 destinasi utama + tombol menu', (t) async {
      NavTarget? tapped;
      var menu = 0;

      await t.pumpWidget(_wrap(IconRail(
        active: NavTarget.newChat,
        online: true,
        onTap: (x) => tapped = x,
        onOpenDrawer: () => menu++,
      )));
      await t.pump(const Duration(milliseconds: 30));

      // Rail kini memuat 4 tujuan utama + 6 tujuan lain (Terminal, VPS, ...).
      for (final label in ['Chat', 'Agent', 'Files', 'Phone', 'Terminal']) {
        expect(find.text(label), findsWidgets, reason: 'rail harus punya $label');
      }
      expect(find.byIcon(Icons.menu), findsOneWidget);

      await t.tap(find.text('Files'));
      await t.pump(const Duration(milliseconds: 50));
      expect(tapped, NavTarget.files);

      await t.tap(find.byIcon(Icons.menu));
      await t.pump(const Duration(milliseconds: 50));
      expect(menu, 1);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tidak overflow di layar pendek', (t) async {
      t.view.physicalSize = const Size(360, 520);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(_wrap(IconRail(
        active: NavTarget.terminal,
        online: false,
        onTap: (_) {},
        onOpenDrawer: () {},
      )));
      await t.pump(const Duration(milliseconds: 30));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  group('markdown: bedakan kode inline vs blok', () {
    testWidgets('inline code dalam kalimat tidak jadi kartu kode penuh',
        (t) async {
      await t.pumpWidget(_wrap(const SizedBox(
        width: 360,
        child: MarkdownView(
          'Panggil `server.py` lalu lihat hasilnya di `logs/app.txt` sekarang.',
        ),
      )));
      await t.pump(const Duration(milliseconds: 60));

      // Tidak boleh ada tombol "Salin" milik _CodeBlock untuk span inline.
      expect(find.byIcon(Icons.copy_rounded), findsNothing,
          reason: 'inline code harus tetap menyatu dengan teks');
      expect(find.textContaining('server.py'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('blok kode berpagar tetap dirender sebagai kartu', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(
        width: 360,
        child: MarkdownView('```dart\nvoid main() {}\n```\n'),
      )));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.byIcon(Icons.copy_rounded), findsOneWidget,
          reason: 'blok kode harus punya tombol salin');
      expect(find.textContaining('void main'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  group('drawer setelah rail', () {
    testWidgets('item Workspace pindah ke rail, drawer tetap punya Infra',
        (t) async {
      await t.pumpWidget(_wrap(SizedBox(
        width: 320,
        child: MyosaDrawer(
          onNavigate: (_) async {},
          onOpenSession: (_) async {},
          activeSessionId: 'default',
          activeTarget: NavTarget.newChat,
        ),
      )));
      await t.pump(const Duration(milliseconds: 60));

      // Workspace sudah pindah ke rail -> tidak diduplikasi di drawer.
      expect(find.text('Terminal'), findsNothing);
      expect(find.text('Phone Control'), findsNothing);
      // Seksi infrastruktur tetap ada.
      expect(find.text('INFRASTRUCTURE'), findsOneWidget);
      expect(find.text('New Chat'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
