import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/chat_controller.dart';
import 'package:myosa_app/chat_screen.dart';
import 'package:myosa_app/myosa_drawer.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v2.0.0 desain ulang layar utama', () {
    testWidgets('palet gelap #121214 & #1E1E22', (t) async {
      expect(Ag.bg, const Color(0xFF121214));
      expect(Ag.panel, const Color(0xFF1E1E22));
      expect(Ag.composer, const Color(0xFF1E1E22));
    });

    testWidgets('header: satu tombol menu, pil status, satu tombol chat baru',
        (t) async {
      final c = ChatController();
      await t.pumpWidget(_wrap(ChatScreen(
        controller: c,
        onOpenDrawer: () {},
      )));
      await t.pump(const Duration(milliseconds: 60));

      // satu hamburger saja
      expect(find.byKey(const ValueKey('btn-menu')), findsOneWidget);
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      // pil status dengan nama + status izin
      expect(find.byKey(const ValueKey('status-pill')), findsOneWidget);
      // titik indikator hijau untuk status "server siap" (terhubung)
      expect(find.byKey(const ValueKey('status-dot')), findsOneWidget);
      // status pill bisa diketuk untuk melihat rincian server
      await t.tap(find.byKey(const ValueKey('status-pill')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Status server'), findsOneWidget);
      expect(find.text('L1 normal'), findsWidgets);
      await t.tapAt(const Offset(10, 10));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Myosa AI'), findsOneWidget);
      expect(find.text('L1 normal'), findsOneWidget);
      // tombol obrolan baru
      expect(find.byKey(const ValueKey('btn-new-chat')), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('empty state: sapaan tengah + saran horizontal di atas composer',
        (t) async {
      final c = ChatController();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.text('Halo, ada yang bisa dibantu di server?'), findsOneWidget);

      // kartu saran berupa daftar horizontal (bukan menumpuk vertikal)
      final strip = find.byKey(const ValueKey('saran-strip'));
      expect(strip, findsOneWidget);
      final list = t.widget<ListView>(strip);
      expect(list.scrollDirection, Axis.horizontal);
      expect(find.text('Ringkas folder /root'), findsOneWidget);

      // urutan: strip saran berada di atas kapsul composer
      final yStrip = t.getTopLeft(strip).dy;
      final yPill = t.getTopLeft(find.byKey(const ValueKey('composer-pill'))).dy;
      expect(yStrip < yPill, isTrue,
          reason: 'saran harus tepat di atas kolom input');
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('composer kapsul: + di kiri, field maks 4 baris, kirim di kanan',
        (t) async {
      final c = ChatController();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.byKey(const ValueKey('composer-plus')), findsOneWidget);
      expect(find.byKey(const ValueKey('composer-field')), findsOneWidget);
      expect(find.text('Tanya Myosa…'), findsOneWidget);

      final field = t.widget<TextField>(find.byKey(const ValueKey('composer-field')));
      expect(field.maxLines, 4);
      expect(field.minLines, 1);

      // urutan horizontal: + < field < tombol kirim
      final plusX = t.getCenter(find.byKey(const ValueKey('composer-plus'))).dx;
      final fieldX = t.getCenter(find.byKey(const ValueKey('composer-field'))).dx;
      final sendX = t.getCenter(find.byIcon(Icons.arrow_upward_rounded)).dx;
      expect(plusX < fieldX && fieldX < sendX, isTrue);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('tanpa overflow di layar HP sempit & pendek', (t) async {
      t.view.physicalSize = const Size(1080, 1920);
      t.view.devicePixelRatio = 3.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      final c = ChatController();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 60));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('drawer memuat menu Chat/Agent/Files/Term/Phone + riwayat',
        (t) async {
      await t.pumpWidget(_wrap(SizedBox(
        width: 300,
        child: MyosaDrawer(
          onNavigate: (_) async {},
          onOpenSession: (_) async {},
          activeSessionId: 'default',
          activeTarget: NavTarget.newChat,
        ),
      )));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.text('NAVIGASI'), findsOneWidget);
      for (final l in ['Chat', 'Agent', 'Files', 'Term', 'Phone']) {
        expect(find.text(l), findsWidgets, reason: 'drawer harus punya $l');
      }
      expect(find.text('Chat History'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
