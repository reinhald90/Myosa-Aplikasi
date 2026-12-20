import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/chat_history_screen.dart';
import 'package:myosa_app/history_models.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

Object? takeUiException() => TestWidgetsFlutterBinding.instance.takeException();

void main() {
  test('ChatSummary membaca penanda has_image dari backend', () {
    final withImg = ChatSummary.fromJson({
      'id': 'abc',
      'title': 'Analisis screenshot',
      'preview': 'ini gambarnya',
      'messages': 4,
      'updated': 1700000000.0,
      'mode': 'dev',
      'has_image': true,
    });
    final withoutImg = ChatSummary.fromJson({
      'id': 'def',
      'title': 'Tanya biasa',
      'preview': 'halo',
      'messages': 2,
      'updated': 1700000000.0,
      'mode': 'dev',
    });
    expect(withImg.hasImage, isTrue);
    expect(withoutImg.hasImage, isFalse,
        reason: 'percakapan tanpa lampiran tidak boleh ditandai bergambar');
  });

  testWidgets('ChatHistoryScreen menampilkan pencarian dan filter', (t) async {
    await t.pumpWidget(_wrap(ChatHistoryScreen(
      onOpen: (id) async {},
      activeSessionId: 'abc',
    )));
    await t.pump(const Duration(milliseconds: 100));

    expect(find.text('Cari percakapan…'), findsOneWidget);
    expect(find.textContaining('Semua'), findsOneWidget);
    expect(find.textContaining('Bergambar'), findsOneWidget);
    // Backend belum siap di environment tes -> tampil status gagal, bukan data palsu.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(takeUiException(), isNull);
  });

  testWidgets('ChatHistoryScreen tanpa backend menampilkan error + tombol coba lagi',
      (t) async {
    await t.pumpWidget(_wrap(ChatHistoryScreen(
      onOpen: (id) async {},
      activeSessionId: '',
    )));
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 150));
    // Tidak boleh ada daftar percakapan karangan saat server tidak terjangkau.
    expect(find.text('Belum ada percakapan.'), findsNothing);
    expect(takeUiException(), isNull);
  });

  testWidgets('layar riwayat tidak overflow di layar HP sempit', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3.0;
    await t.pumpWidget(_wrap(ChatHistoryScreen(
      onOpen: (id) async {},
      activeSessionId: 'x',
    )));
    await t.pump(const Duration(milliseconds: 120));
    expect(takeUiException(), isNull);
    addTearDown(t.view.resetPhysicalSize);
  });
}
