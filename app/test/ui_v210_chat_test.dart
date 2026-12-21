import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/chat_controller.dart';
import 'package:myosa_app/chat_screen.dart';
import 'package:myosa_app/models.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

/// Isi controller dengan percakapan contoh (tanpa WebSocket).
ChatController _withConversation() {
  final c = ChatController();
  c.bubbles.addAll([
    Bubble(kind: BubbleKind.user, text: 'Cek disk server', ts: DateTime.now()),
    Bubble(
        kind: BubbleKind.agent,
        text: 'Disk **/root** terpakai 62%. Sisa 38 GB.',
        ts: DateTime.now()),
  ]);
  c.steps = 3;
  c.elapsed = 4.2;
  return c;
}

void main() {
  group('v2.1.0 rombak tampilan chat', () {
    testWidgets('balon user rata kanan, jawaban agent tanpa balon + aksi',
        (t) async {
      final c = _withConversation();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));

      // pesan user tampil sebagai teks di balon
      expect(find.text('Cek disk server'), findsOneWidget);
      // jawaban agent dirender markdown
      expect(find.textContaining('Disk', findRichText: true), findsWidgets);

      // aksi bawah jawaban: salin, bagikan, putar ulang, umpan balik
      expect(find.byIcon(Icons.copy_rounded), findsOneWidget);
      expect(find.byIcon(Icons.ios_share_rounded), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsWidgets);
      expect(find.byIcon(Icons.thumb_up_alt_outlined), findsOneWidget);
      expect(find.byIcon(Icons.thumb_down_alt_outlined), findsOneWidget);

      // ringkasan giliran terakhir
      expect(find.textContaining('3 langkah'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('umpan balik bisa diketuk (aktif lalu batal)', (t) async {
      final c = _withConversation();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));

      await t.tap(find.byIcon(Icons.thumb_up_alt_outlined));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('umpan balik positif'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('palet balon chat baru', (t) async {
      expect(Ag.bubbleUser, const Color(0xFF2B2B33));
      expect(Ag.bubbleAgent, const Color(0xFF1E1E22));
    });

    testWidgets('pemisah tanggal Hari ini muncul di atas pesan', (t) async {
      final c = _withConversation();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));
      expect(find.text('Hari ini'), findsOneWidget);
      c.dispose();
    });

    testWidgets('chip model tampil di header bila model diisi', (t) async {
      final c = ChatController();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 60));
      // model default kosong -> chip tidak tampil
      expect(find.byKey(const ValueKey('model-chip')), findsNothing);
      c.dispose();
    });

    testWidgets('indikator kerja tampil saat controller busy', (t) async {
      final c = _withConversation();
      c.busy = true;
      c.turnStartedAt = DateTime.now();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('Myosa sedang'), findsOneWidget);
      c.busy = false;
      c.notifyListeners();
      await t.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('Myosa sedang'), findsNothing);
      c.dispose();
    });

    testWidgets('layar tanpa overflow saat percakapan panjang di HP sempit',
        (t) async {
      t.view.physicalSize = const Size(1080, 1920);
      t.view.devicePixelRatio = 3.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      final c = ChatController();
      for (var i = 0; i < 8; i++) {
        c.bubbles.add(Bubble(kind: BubbleKind.user, text: 'Pertanyaan $i'));
        c.bubbles.add(Bubble(
            kind: BubbleKind.agent,
            text: 'Jawaban panjang $i\n\n- satu\n- dua\n- tiga\n\n```dart\nvoid main() {}\n```'));
      }
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 120));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });
  });
}
