import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/artifacts_v400.dart';
import 'package:myosa_app/chat_controller.dart';
import 'package:myosa_app/chat_mode.dart';
import 'package:myosa_app/chat_native.dart';
import 'package:myosa_app/chat_rich.dart';
import 'package:myosa_app/chat_screen.dart';
import 'package:myosa_app/models.dart';
import 'package:myosa_app/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

ChatController _percakapan() {
  final c = ChatController();
  c.bubbles.addAll([
    Bubble(kind: BubbleKind.user, text: 'Buat fungsi python', ts: DateTime.now()),
    Bubble(
      kind: BubbleKind.agent,
      text: 'Ini kodenya:\n```python\ndef halo():\n    return "hai"\nprint(1)\n'
          'print(2)\nprint(3)\nprint(4)\nprint(5)\n```\nSelesai.',
      ts: DateTime.now(),
    ),
    Bubble(
        kind: BubbleKind.tool,
        tool: 'bash',
        args: const {'cmd': 'ls'},
        output: 'total 0\nfile.txt',
        ok: true,
        ts: DateTime.now()),
    Bubble(
        kind: BubbleKind.tool,
        tool: 'write_file',
        args: const {'path': '/tmp/a.txt', 'content': 'x'},
        output: '',
        ok: true,
        ts: DateTime.now()),
  ]);
  return c;
}

void main() {
  group('v5.0.0 mode tampilan percakapan', () {
    test('versi aplikasi 5.0.0 build 24', () {
      expect(AppVersion.name, '5.0.0');
      expect(AppVersion.build, 24);
    });

    test('label & kunci mode', () {
      expect(ChatMode.native.label, 'Native Chat');
      expect(ChatMode.rich.label, 'Rich Chat');
      expect(ChatMode.auto.label, 'Auto Mode');
      expect(chatModeFromKey('native'), ChatMode.native);
      expect(chatModeFromKey('rich'), ChatMode.rich);
      expect(chatModeFromKey('ngawur'), ChatMode.auto);
    });

    test('preferensi mode tersimpan dan terbaca ulang', () async {
      SharedPreferences.setMockInitialValues({});
      await ChatModeStore.instance.set(ChatMode.rich);
      expect(ChatModeStore.instance.mode, ChatMode.rich);
      // simulasi restart: store baru membaca dari SharedPreferences
      final p = await SharedPreferences.getInstance();
      expect(p.getString('myosa.chatMode'), 'rich');
      await ChatModeStore.instance.set(ChatMode.auto);
    });

    test('Auto Mode: teks biasa -> Native, kode/tabel/gambar -> Rich', () {
      expect(autoWantsRich(kind: 'agent', text: 'Halo, apa kabar?'), isFalse);
      expect(autoWantsRich(kind: 'agent', text: '```python\nprint(1)\n```'), isTrue);
      expect(
          autoWantsRich(
              kind: 'agent', text: '| a | b |\n|---|---|\n| 1 | 2 |'),
          isTrue);
      expect(autoWantsRich(kind: 'agent', text: 'lihat ![foto](http://x/y.png)'), isTrue);
      expect(autoWantsRich(kind: 'agent', text: 'ok', hasAttachments: true), isTrue);
      expect(autoWantsRich(kind: 'approval', text: ''), isTrue);
      expect(autoWantsRich(kind: 'tool', text: '', hasDiff: true), isTrue);
    });

    test('ContentParser memisahkan teks, kode, tabel, gambar', () {
      final blocks = ContentParser.parse(
          'Halo\n```dart\nvoid main() {}\n```\n| a | b |\n|---|---|\n| 1 | 2 |\n'
          '![x](http://x/y.png)');
      final kinds = blocks.map((b) => b.kind).toList();
      expect(kinds, containsAll([
        ChatBlockKind.text,
        ChatBlockKind.code,
        ChatBlockKind.table,
        ChatBlockKind.image
      ]));
      expect(blocks.firstWhere((b) => b.kind == ChatBlockKind.code).lang, 'dart');
    });

    testWidgets('Native Chat: teks bersih + blok kode, tanpa kartu artifact',
        (t) async {
      final b = _percakapan().bubbles[1];
      await t.pumpWidget(_wrap(NativeChatRenderer(bubble: b)));
      expect(find.textContaining('Ini kodenya'), findsOneWidget);
      expect(find.textContaining('def halo'), findsOneWidget);
      // tidak ada kartu artifact di mode Native
      expect(find.byType(ArtifactCard), findsNothing);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('Rich Chat: kartu artifact + markdown', (t) async {
      final b = _percakapan().bubbles[1];
      await t.pumpWidget(_wrap(RichChatRenderer(bubble: b)));
      expect(find.byType(ArtifactCard), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('Rich Chat: approval interaktif memanggil callback', (t) async {
      String? id;
      bool? allow;
      final b = Bubble(
          kind: BubbleKind.approval,
          tool: 'bash',
          args: const {'cmd': 'ls'},
          approvalId: 'ap1',
          risk: 'medium');
      await t.pumpWidget(_wrap(RichChatRenderer(
        bubble: b,
        onApproval: (i, a, {bool always = false}) {
          id = i;
          allow = a;
        },
      )));
      expect(find.textContaining('Izin diperlukan'), findsOneWidget);
      await t.tap(find.text('Izinkan'));
      expect(id, 'ap1');
      expect(allow, isTrue);
    });

    testWidgets('ganti mode di chat tidak menduplikasi pesan', (t) async {
      SharedPreferences.setMockInitialValues({});
      await ChatModeStore.instance.set(ChatMode.native);
      final c = _percakapan();
      await t.pumpWidget(_wrap(ChatScreen(controller: c, onOpenDrawer: () {})));
      await t.pump(const Duration(milliseconds: 60));
      // satu pesan user, satu jawaban agent, dua tool = 4 row
      expect(find.text('Buat fungsi python'), findsOneWidget);
      expect(find.textContaining('Ini kodenya'), findsOneWidget);
      expect(find.byType(ArtifactCard), findsNothing);

      // ganti ke Rich tanpa restart
      await ChatModeStore.instance.set(ChatMode.rich);
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Buat fungsi python'), findsOneWidget);
      expect(find.textContaining('Ini kodenya'), findsOneWidget);
      expect(find.byType(ArtifactCard), findsOneWidget);

      // ganti ke Auto: jawaban berkode tetap Rich
      await ChatModeStore.instance.set(ChatMode.auto);
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Buat fungsi python'), findsOneWidget);
      expect(find.byType(ArtifactCard), findsOneWidget);

      // kembali ke Native: kartu hilang, isi tetap
      await ChatModeStore.instance.set(ChatMode.native);
      await t.pump(const Duration(milliseconds: 60));
      expect(find.byType(ArtifactCard), findsNothing);
      expect(find.textContaining('Ini kodenya'), findsOneWidget);
      await ChatModeStore.instance.set(ChatMode.auto);
    });
  });
}
