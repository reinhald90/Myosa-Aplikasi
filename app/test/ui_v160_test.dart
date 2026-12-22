import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/command_card.dart';
import 'package:myosa_app/control_island.dart';
import 'package:myosa_app/models.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

Bubble _bubble({
  String tool = 'bash',
  Map<String, dynamic> args = const {},
  String output = '',
  bool pending = false,
  bool ok = true,
}) =>
    Bubble(
      kind: BubbleKind.tool,
      tool: tool,
      args: args,
      output: output,
      pending: pending,
      ok: ok,
    );

void main() {
  group('CommandCard (gaya terminal)', () {
    testWidgets('menampilkan caret prompt, nama tool, dan status', (t) async {
      await t.pumpWidget(_wrap(CommandCard(
        bubble: _bubble(args: {'cmd': 'ls -la /root'}, output: 'total 12'),
      )));
      await t.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('myosa-tool-bullet')), findsOneWidget);
      expect(find.textContaining('bash', findRichText: true), findsWidgets);
      expect(find.byType(CommandCard), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('status berjalan saat pending', (t) async {
      await t.pumpWidget(_wrap(
        CommandCard(bubble: _bubble(pending: true, args: {'cmd': 'sleep 5'})),
      ));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(CommandCard), findsOneWidget);
      expect(find.textContaining('sleep 5', findRichText: true), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('status gagal saat ok=false', (t) async {
      await t.pumpWidget(_wrap(CommandCard(
        bubble: _bubble(ok: false, args: {'cmd': 'false'}, output: 'ERROR'),
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(CommandCard), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('keluaran tersembunyi lalu terbuka saat diketuk', (t) async {
      await t.pumpWidget(_wrap(CommandCard(
        bubble: _bubble(args: {'cmd': 'echo hai'}, output: 'HALO-KELUARAN'),
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('HALO-KELUARAN'), findsNothing);

      await t.tap(find.byKey(const ValueKey('myosa-tool-bullet')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('HALO-KELUARAN'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('write_file menampilkan blok diff +', (t) async {
      await t.pumpWidget(_wrap(CommandCard(
        bubble: _bubble(
          tool: 'write_file',
          args: {'path': '/root/a.txt', 'content': 'baris satu\nbaris dua'},
        ),
        defaultOpen: true,
      )));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('+ baris satu'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tidak overflow pada perintah sangat panjang', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(_wrap(CommandCard(
        bubble: _bubble(args: {
          'cmd': 'find /root -name "*.dart" -exec grep -l "myosa" {} \\; '
              '| head -50 | xargs -I{} echo "berkas: {}"'
        }),
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  group('Dynamic Island kendali HP', () {
    testWidgets('tidak tampil saat idle', (t) async {
      await t.pumpWidget(_wrap(const ControlIsland(active: false)));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Myosa mengendalikan HP'), findsNothing);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tampil saat aktif dengan aksi dan durasi', (t) async {
      await t.pumpWidget(_wrap(ControlIsland(
        active: true,
        action: 'tap',
        detail: '540,1200',
        startedAt: DateTime.now().subtract(const Duration(seconds: 12)),
        busy: true,
      )));
      await t.pump(const Duration(milliseconds: 50));

      expect(find.text('Myosa mengendalikan HP'), findsOneWidget);
      expect(find.textContaining('tap'), findsWidgets);
      expect(find.textContaining('12s'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('ikon berubah sesuai jenis aksi', (t) async {
      await t.pumpWidget(_wrap(const ControlIsland(
        active: true,
        action: 'screenshot',
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byIcon(Icons.screenshot_monitor), findsOneWidget);

      await t.pumpWidget(_wrap(const ControlIsland(
        active: true,
        action: 'input_text',
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byIcon(Icons.keyboard_alt_outlined), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tidak overflow di layar sempit dengan teks panjang', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(_wrap(ControlIsland(
        active: true,
        action: 'input_text',
        detail: 'teks yang sangat panjang sekali untuk menguji elipsis',
        startedAt: DateTime.now().subtract(const Duration(minutes: 3)),
        busy: true,
      )));
      await t.pump(const Duration(milliseconds: 50));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
