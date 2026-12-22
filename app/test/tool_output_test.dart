import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/tool_output_view.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

Object? takeUiException() => TestWidgetsFlutterBinding.instance.takeException();

void main() {
  testWidgets('ToolOutputView menampilkan isi, jumlah baris, dan tombol aksi',
      (t) async {
    await t.pumpWidget(_wrap(const ToolOutputView(
      text: 'total 12\ndrwxr-xr-x 2 root root 4096 Dec 20 .\n-rw-r--r-- 1 root root 10 file.txt',
    )));
    await t.pump();

    expect(find.textContaining('output · 3 baris'), findsOneWidget);
    expect(find.textContaining('drwxr-xr-x'), findsOneWidget);
    expect(find.byTooltip('Salin output'), findsOneWidget);
    expect(find.byTooltip('Bagikan output'), findsOneWidget);
    expect(takeUiException(), isNull);
  });

  testWidgets('ToolOutputView menyalin teks ke clipboard', (t) async {
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    await t.pumpWidget(_wrap(const ToolOutputView(text: 'baris satu\nbaris dua')));
    await t.pump();
    await t.tap(find.byTooltip('Salin output'));
    await t.pump();
    expect(copied, 'baris satu\nbaris dua');
    expect(find.text('Output disalin'), findsOneWidget);

    // Selesaikan timer SnackBar + penanda "tersalin" sebelum tes ditutup.
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('ToolOutputView meringkas output panjang lalu bisa dibuka semua',
      (t) async {
    final text = List.generate(20, (i) => 'baris $i').join('\n');
    await t.pumpWidget(_wrap(SizedBox(
      height: 400,
      child: ToolOutputView(text: text, initiallyExpanded: false),
    )));
    await t.pump();

    // Hanya 6 baris ditampilkan + tawaran membuka sisanya.
    expect(find.textContaining('+ 14 baris lagi'), findsOneWidget);
    expect(find.text('baris 19'), findsNothing);
    await t.tap(find.textContaining('+ 14 baris lagi'));
    await t.pump();
    expect(find.text('baris 19'), findsOneWidget);
    expect(takeUiException(), isNull);
  });

  testWidgets('ToolOutputView menandai baris ERROR dengan warna bahaya', (t) async {
    await t.pumpWidget(_wrap(const ToolOutputView(
      text: 'ERROR: perintah tidak ditemukan\nok',
      ok: false,
    )));
    await t.pump();
    final errText = t.widget<Text>(find.text('ERROR: perintah tidak ditemukan'));
    expect(errText.style?.color, Ag.danger);
    expect(takeUiException(), isNull);
  });

  testWidgets('ToolOutputView menampilkan indikator token (v8.4.0)', (t) async {
    await t.pumpWidget(_wrap(const ToolOutputView(
      text: 'baris satu\nbaris dua',
      tokensIn: 1200,
      tokensOut: 300,
    )));
    await t.pump();
    expect(find.byKey(const ValueKey('tool-output-tokens')), findsOneWidget);
    expect(find.textContaining('token 1.5k'), findsOneWidget);
    expect(find.textContaining('masuk 1.2k'), findsOneWidget);
    expect(find.textContaining('keluar 300'), findsOneWidget);
  });

  testWidgets('ToolOutputView tanpa token -> baris token tidak tampil', (t) async {
    await t.pumpWidget(_wrap(const ToolOutputView(text: 'x')));
    await t.pump();
    expect(find.byKey(const ValueKey('tool-output-tokens')), findsNothing);
  });
}
