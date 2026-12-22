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
  group('v3.2.0 cek model hidup/mati', () {
    test('versi aplikasi 7.7.0 build 34', () {
      expect(AppVersion.name, '7.7.0');
      expect(AppVersion.build, 34);
    });

    test('perintah /health ada di daftar slash', () {
      final h = kSlashCommands.where((c) => c.name == 'health').toList();
      expect(h.length, 1);
      expect(h.first.usage, contains('/health'));
      expect(h.first.desc.toLowerCase(), contains('hidup'));
    });

    test('pencocokan /he menemukan health', () {
      final m = matchSlashCommands('/he');
      expect(m.map((c) => c.name), contains('health'));
    });

    testWidgets('kartu hasil health menampilkan HIDUP dan MATI', (t) async {
      await t.pumpWidget(_wrap(const SlashResultCard(
        result: SlashResult(
            'health', 'Hidup 1 · Mati 1 · total 2\n  HIDUP gpt-5.2  812ms\n  MATI  gpt-6  HTTP 403'),
      )));
      expect(find.textContaining('HIDUP'), findsOneWidget);
      expect(find.textContaining('MATI'), findsOneWidget);
    });
  });
}
