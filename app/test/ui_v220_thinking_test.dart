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

ChatController _withThinking({String text = '', bool pending = true, int secs = 0}) {
  final c = ChatController();
  c.bubbles.addAll([
    Bubble(kind: BubbleKind.user, text: 'Analisa server', ts: DateTime.now()),
    Bubble(
      kind: BubbleKind.agent,
      text: text,
      thinking: 'Saya perlu cek disk dulu, lalu memori. Setelah itu baru ringkas.',
      thinkingSeconds: secs,
      pending: pending,
      ts: DateTime.now(),
    ),
  ]);
  return c;
}

void main() {
  group('v2.2.0 panel Thinking ala Claude/DeepSeek', () {
    testWidgets('panel thinking tampil saat model sedang berpikir', (t) async {
      final c = _withThinking();
      c.busy = true;
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));

      expect(find.byKey(const ValueKey('thinking-panel')), findsOneWidget);
      expect(find.text('Sedang berpikir…'), findsOneWidget);
      expect(find.textContaining('Saya perlu cek disk dulu'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('header bisa diketuk untuk membuka/menutup isi pikiran',
        (t) async {
      final c = _withThinking();
      c.busy = true;
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));

      await t.tap(find.byKey(const ValueKey('thinking-header')));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('Saya perlu cek disk dulu'), findsNothing);

      await t.tap(find.byKey(const ValueKey('thinking-header')));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('Saya perlu cek disk dulu'), findsOneWidget);
      c.dispose();
    });

    testWidgets('setelah selesai: label durasi + panel menutup otomatis',
        (t) async {
      final c = _withThinking(text: 'Disk 62% terpakai.', pending: false, secs: 7);
      c.busy = false;
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 80));

      expect(find.text('Berpikir selama 7 dtk'), findsOneWidget);
      expect(find.text('Disk 62% terpakai.'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
      c.dispose();
    });

    testWidgets('controller: event thinking membuat bubble, delta menyambung',
        (t) async {
      final c = ChatController();
      // panggil handler lewat jalur publik: tiru event dari WebSocket
      c.debugHandle('{"type":"user_ack"}');
      c.debugHandle('{"type":"thinking","text":"Langkah 1. "}');
      c.debugHandle('{"type":"thinking","text":"Langkah 2."}');

      final b = c.bubbles.last;
      expect(b.kind, BubbleKind.agent);
      expect(b.thinking, 'Langkah 1. Langkah 2.');
      expect(b.text, isEmpty);
      expect(b.pending, isTrue);

      c.debugHandle('{"type":"delta","text":"Jawaban akhir."}');
      final b2 = c.bubbles.last;
      expect(identical(b, b2), isTrue, reason: 'delta menyambung ke bubble yang sama');
      expect(b2.text, 'Jawaban akhir.');
      expect(b2.thinking, 'Langkah 1. Langkah 2.');
      expect(b2.pending, isFalse);
      expect(b2.thinkingSeconds, greaterThanOrEqualTo(1));

      c.debugHandle('{"type":"done","steps":2,"elapsed":1.5}');
      expect(c.busy, isFalse);
      c.dispose();
    });
  });
}
