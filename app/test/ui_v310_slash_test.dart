import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/slash_commands.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v3.1.0 perintah garis miring (/slash)', () {
    test('versi aplikasi 7.9.1 build 37', () {
      expect(AppVersion.name, '7.9.1');
      expect(AppVersion.build, 37);
      expect(AppVersion.label, '7.9.1 (37)');
    });

    test('daftar perintah punya inti seperti Claude/ChatGPT', () {
      final names = kSlashCommands.map((c) => c.name).toSet();
      for (final n in [
        'help', 'new', 'clear', 'compact', 'memory', 'persona', 'model',
        'mode', 'deep', 'perm', 'mcp', 'search', 'stats', 'schedule',
        'webhook', 'backup', 'vault', 'doctor', 'status',
      ]) {
        expect(names.contains(n), isTrue, reason: '/$n hilang');
      }
      expect(kSlashCommands.length, greaterThanOrEqualTo(20));
    });

    test('pencocokan awalan dan persis', () {
      expect(matchSlashCommands('').isEmpty, isTrue);
      expect(matchSlashCommands('halo').isEmpty, isTrue);
      final m = matchSlashCommands('/mo');
      expect(m.map((c) => c.name), containsAll(['model', 'mode']));
      final exact = matchSlashCommands('/mode');
      expect(exact.first.name, 'mode');
      expect(matchSlashCommands('/mode dev').isEmpty, isTrue);
    });

    test('usage menampilkan argumen', () {
      final mode = kSlashCommands.firstWhere((c) => c.name == 'mode');
      expect(mode.usage, contains('/mode'));
      expect(mode.usage, contains('dev'));
    });

    testWidgets('menu saran perintah tampil dan bisa dipilih', (t) async {
      SlashCommand? picked;
      await t.pumpWidget(_wrap(SlashCommandMenu(
        items: matchSlashCommands('/mem'),
        onPick: (c) => picked = c,
      )));
      expect(find.byKey(const ValueKey('slash-menu')), findsOneWidget);
      expect(find.text('/memory'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('slash-item-memory')));
      expect(picked?.name, 'memory');
    });

    testWidgets('lembar bantuan /help menampilkan semua perintah', (t) async {
      await t.pumpWidget(_wrap(const SlashHelpSheet()));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Perintah garis miring'), findsOneWidget);
      expect(find.textContaining('/help'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('kartu hasil slash merender judul dan isi', (t) async {
      await t.pumpWidget(_wrap(const SlashResultCard(
        result: SlashResult('status', 'model : gpt-5.2\nmode : dev'),
      )));
      expect(find.text('status'), findsOneWidget);
      expect(find.textContaining('gpt-5.2'), findsOneWidget);
    });
  });
}
