import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/command_palette.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) =>
    MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

const _aksi = [
  PaletteAction(
      id: 'search',
      title: 'Cari di percakapan',
      icon: Icons.search_rounded,
      group: 'Chat'),
  PaletteAction(
      id: 'model',
      title: 'Ganti model',
      icon: Icons.memory_outlined,
      group: 'Model'),
  PaletteAction(
      id: 'github',
      title: 'GitHub: repo, PR, berkas',
      icon: Icons.hub_outlined,
      group: 'Integrasi'),
];

void main() {
  group('Command Palette', () {
    testWidgets('menampilkan semua aksi dan bisa dipilih', (t) async {
      String? picked;
      await t.pumpWidget(MaterialApp(
        theme: Ag.theme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  picked = await showCommandPalette(ctx, _aksi);
                },
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      ));

      await t.tap(find.text('buka'));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Cari di percakapan'), findsOneWidget);
      expect(find.text('Ganti model'), findsOneWidget);
      expect(find.text('GitHub: repo, PR, berkas'), findsOneWidget);

      await t.ensureVisible(find.text('Ganti model'));
      await t.pump(const Duration(milliseconds: 200));
      await t.tap(find.text('Ganti model'), warnIfMissed: false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(picked, 'model');
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('pencarian menyaring aksi', (t) async {
      await t.pumpWidget(_wrap(const SizedBox(
        height: 600,
        child: CommandPalette(actions: _aksi),
      )));
      await t.pump(const Duration(milliseconds: 80));

      await t.enterText(find.byType(TextField), 'github');
      await t.pump(const Duration(milliseconds: 80));
      expect(find.text('GitHub: repo, PR, berkas'), findsOneWidget);
      expect(find.text('Ganti model'), findsNothing);

      await t.enterText(find.byType(TextField), 'zzz-tidak-ada');
      await t.pump(const Duration(milliseconds: 80));
      expect(find.text('tidak ada aksi yang cocok'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
