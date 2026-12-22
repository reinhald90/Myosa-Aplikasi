import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/compare_screen_v830.dart';
import 'package:myosa_app/knowledge_screen_v830.dart';
import 'package:myosa_app/research_screen_v830.dart';
import 'package:myosa_app/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v8.3.0: layar Deep Research, Perpustakaan Pengetahuan, Bandingkan Model
/// bisa dirender tanpa backend (pesan gagal jujur, bukan crash).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget wrap(Widget child) => MaterialApp(
        theme: Ag.theme(),
        home: Scaffold(body: child),
      );

  test('versi 8.3.0 build 41', () {
    expect(AppVersion.name, '8.3.0');
    expect(AppVersion.build, 41);
  });

  testWidgets('ResearchScreen punya kolom topik + tombol Riset', (t) async {
    await t.pumpWidget(wrap(const ResearchScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Riset'), findsOneWidget);
  });

  testWidgets('KnowledgeScreen punya cari + tambah', (t) async {
    await t.pumpWidget(wrap(const KnowledgeScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Cari'), findsOneWidget);
    expect(find.text('Tambah'), findsOneWidget);
  });

  testWidgets('CompareScreen punya 2 kolom + tombol Bandingkan', (t) async {
    await t.pumpWidget(wrap(const CompareScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Bandingkan'), findsOneWidget);
  });
}
