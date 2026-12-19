import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/agent_models.dart';
import 'package:myosa_app/failover.dart';
import 'package:myosa_app/markdown_view.dart';
import 'package:myosa_app/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

void main() {
  test('FailoverManager: URL kosong dianggap tidak sehat', () async {
    final h = await FailoverManager.instance.check('primary', '');
    expect(h.ok, isFalse);
    expect(h.detail, 'URL kosong');
  });

  test('FailoverManager: host tidak terjangkau = gagal, bukan sukses palsu', () async {
    final h = await FailoverManager.instance.check(
        'primary', 'http://127.0.0.1:1');
    expect(h.ok, isFalse);
  });

  test('ambang failover 2 kegagalan berturut', () {
    expect(FailoverManager.failThreshold, 2);
  });

  test('failover memicu onSwitched (reconnect klien)', () async {
    SharedPreferences.setMockInitialValues({});
    final fo = FailoverManager.instance;
    var called = 0;
    fo.busy = false;
    fo.onSwitched = () async => called++;
    fo.primaryUrl = 'http://127.0.0.1:1';
    fo.secondaryUrl = 'http://127.0.0.1:1';
    // pindah manual ke primer tetap memicu reconnect
    await fo.switchTo(false);
    expect(called, 1);
    fo.onSwitched = null;
  });

  test('AgentSettings membaca tingkat izin', () {
    final s = AgentSettings.instance;
    s.permLevels = {
      '0': {'name': 'BACA', 'desc': 'baca saja'},
      '3': {'name': 'PENUH', 'desc': 'semua'},
    };
    s.perm = 3;
    expect(s.permName(), 'PENUH');
    s.perm = 0;
    expect(s.permName(), 'BACA');
  });

  test('TeamRole lengkap 6 peran', () {
    expect(TeamRole.all.length, 6);
    expect(TeamRole.all.map((e) => e.id).toList(),
        ['arsitek', 'peneliti', 'bangun1', 'bangun2', 'penguji', 'keamanan']);
  });

  testWidgets('MarkdownView merender heading, list, dan blok kode', (t) async {
    await t.pumpWidget(_wrap(const MarkdownView(
        '# Judul\n\n- satu\n- dua\n\n```dart\nvoid main() {}\n```\n')));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Judul'), findsWidgets);
    expect(find.textContaining('void main'), findsWidgets);
    expect(takeUiException(), isNull);
  });

  testWidgets('MarkdownView tanpa overflow di layar sempit', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3.0;
    await t.pumpWidget(_wrap(MarkdownView('```\n${"x" * 400}\n```\n')));
    await t.pump(const Duration(milliseconds: 50));
    expect(takeUiException(), isNull);
  });
}

Object? takeUiException() {
  final ex = TestWidgetsFlutterBinding.instance.takeException();
  if (ex != null) return ex;
  return null;
}
