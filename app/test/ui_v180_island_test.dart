import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/control_island.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  group('Dynamic Island panjang', () {
    testWidgets('menampilkan riwayat aksi sebagai chip', (t) async {
      await t.pumpWidget(_wrap(ControlIsland(
        active: true,
        action: 'tap',
        detail: '540,1200',
        history: const ['tap 540,1200', 'swipe', 'screenshot'],
        startedAt: DateTime.now().subtract(const Duration(seconds: 5)),
        busy: true,
      )));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.text('Myosa mengendalikan HP'), findsOneWidget);
      expect(find.text('tap 540,1200'), findsOneWidget);
      expect(find.text('swipe'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('ketuk membuka rincian durasi', (t) async {
      await t.pumpWidget(_wrap(ControlIsland(
        active: true,
        action: 'tap',
        startedAt: DateTime.now().subtract(const Duration(seconds: 7)),
        busy: true,
      )));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.textContaining('aktif '), findsNothing);
      await t.tap(find.text('Myosa mengendalikan HP'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('aktif '), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('tanpa riwayat tetap rapi (bukan error)', (t) async {
      await t.pumpWidget(_wrap(const ControlIsland(active: true, action: 'dump')));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Myosa mengendalikan HP'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('lebar penuh dan tidak overflow di layar sempit', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(_wrap(ControlIsland(
        active: true,
        action: 'input_text',
        detail: 'teks yang sangat panjang sekali untuk menguji elipsis',
        history: const [
          'input_text teks yang sangat panjang sekali',
          'swipe',
          'tap 100,200',
        ],
        startedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        busy: true,
      )));
      await t.pump(const Duration(milliseconds: 60));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('idle tidak menampilkan apa pun', (t) async {
      await t.pumpWidget(_wrap(const ControlIsland(active: false)));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Myosa mengendalikan HP'), findsNothing);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
