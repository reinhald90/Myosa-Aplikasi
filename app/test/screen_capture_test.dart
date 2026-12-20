import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/composer_attachments.dart';
import 'package:myosa_app/screen_capture.dart';
import 'package:myosa_app/theme.dart';

final Uint8List _png1 = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  testWidgets('dialog pratinjau screenshot: kirim / lampirkan / ambil ulang / batal',
      (t) async {
    final shot = PickedAttachment('shot.png', 'image/png', _png1, source: 'screenshot');

    Future<String?> open() async {
      String? result;
      await t.pumpWidget(MaterialApp(
        theme: Ag.theme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await ScreenshotPreviewDialog.show(ctx,
                      image: shot, onRetake: () async => null);
                },
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('buka'));
      await t.pumpAndSettle();
      return result;
    }

    await open();
    expect(find.text('Pratinjau screenshot'), findsOneWidget);
    expect(find.text('Kirim ke chat'), findsOneWidget);
    expect(find.text('Ambil ulang'), findsOneWidget);
    await t.tap(find.text('Kirim ke chat'));
    await t.pumpAndSettle();
    expect(find.text('Pratinjau screenshot'), findsNothing);

    await open();
    await t.tap(find.text('Lampirkan'));
    await t.pumpAndSettle();
    expect(find.text('Pratinjau screenshot'), findsNothing);

    await open();
    await t.tap(find.text('Batal'));
    await t.pumpAndSettle();
    expect(find.text('Pratinjau screenshot'), findsNothing);
  });

  testWidgets('bilah capture aktif menampilkan indikator dan tombol Stop', (t) async {
    var stopped = 0;
    await t.pumpWidget(MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: CaptureActiveBar(capturing: false, onStop: () => stopped++)),
    ));
    expect(find.textContaining('Screen capture aktif'), findsOneWidget);
    await t.tap(find.text('Stop'));
    expect(stopped, 1);

    await t.pumpWidget(MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: CaptureActiveBar(capturing: true, onStop: () {})),
    ));
    expect(find.text('Menangkap layar…'), findsOneWidget);
  });

  test('ScreenCaptureFlow: status awal bukan aktif (tidak mengklaim capture)', () {
    final flow = ScreenCaptureFlow.instance;
    expect(flow.active, isFalse);
    expect(flow.capturing, isFalse);
  });
}
