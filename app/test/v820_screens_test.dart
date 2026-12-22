import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/cache_screen_v820.dart';
import 'package:myosa_app/insight_screen_v820.dart';
import 'package:myosa_app/search_all_screen_v820.dart';
import 'package:myosa_app/snapshot_screen_v820.dart';
import 'package:myosa_app/templates_screen_v820.dart';
import 'package:myosa_app/theme.dart';
import 'package:myosa_app/webbrowse_screen_v820.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v8.2.0: layar baru (Cache, Insight, Template, Pencarian Global, Snapshot,
/// Browser Web) bisa dirender tanpa error dan memakai versi 8.2.0.
///
/// Tanpa backend, layar menampilkan pesan gagal yang jujur — bukan crash.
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

  testWidgets('CacheScreen dirender (tanpa backend -> pesan jujur)',
      (t) async {
    await t.pumpWidget(wrap(const CacheScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(CacheScreen), findsOneWidget);
  });

  testWidgets('InsightScreen dirender', (t) async {
    await t.pumpWidget(wrap(const InsightScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(InsightScreen), findsOneWidget);
  });

  testWidgets('TemplatesScreen dirender', (t) async {
    await t.pumpWidget(wrap(const TemplatesScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Template baru'), findsOneWidget);
  });

  testWidgets('SearchAllScreen punya kolom cari', (t) async {
    await t.pumpWidget(wrap(const SearchAllScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Cari'), findsOneWidget);
  });

  testWidgets('SnapshotScreen dirender', (t) async {
    await t.pumpWidget(wrap(const SnapshotScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Buat snapshot'), findsOneWidget);
  });

  testWidgets('WebBrowseScreen punya kolom cari + URL', (t) async {
    await t.pumpWidget(wrap(const WebBrowseScreen()));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Cari'), findsOneWidget);
    expect(find.text('Buka'), findsOneWidget);
  });
}
