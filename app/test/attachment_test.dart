import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/attachment_model.dart';
import 'package:myosa_app/attachment_view.dart';
import 'package:myosa_app/composer_attachments.dart';
import 'package:myosa_app/models.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

/// PNG 1x1 valid (transparan) untuk pratinjau Image.memory.
final Uint8List _png1 = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Object? takeUiException() => TestWidgetsFlutterBinding.instance.takeException();

void main() {
  group('Attachment model', () {
    test('fromJson mengisi metadata server dan status uploaded', () {
      final a = Attachment.fromJson({
        'attachment_id': 'abcdef1234567890',
        'file_name': 'layar.png',
        'mime_type': 'image/png',
        'file_size': 2048,
        'width': 1080,
        'height': 2400,
        'has_thumb': true,
        'image_url': '/api/attachments/abcdef1234567890',
        'thumbnail_url': '/api/attachments/abcdef1234567890/thumb',
        'created_at': 1700000000.0,
      });
      expect(a.id, 'abcdef1234567890');
      expect(a.isImage, isTrue);
      expect(a.ready, isTrue);
      expect(a.status, UploadStatus.uploaded);
      expect(a.progress, 1);
      expect(a.sizeLabel, '2.0 KB');
      expect(a.toMeta()['attachment_id'], 'abcdef1234567890');
      expect(a.toMeta().containsKey('bytes'), isFalse,
          reason: 'isi file tidak boleh ikut metadata');
    });

    test('status awal pending, busy true sebelum upload', () {
      final a = Attachment(
          fileName: 'foto.jpg',
          mimeType: 'image/jpeg',
          bytes: Uint8List.fromList([1, 2, 3]));
      expect(a.ready, isFalse);
      expect(a.busy, isTrue);
      expect(a.progress, 0);
    });
  });

  test('mimeForName mengenali gambar dan dokumen', () {
    expect(mimeForName('a.PNG'), 'image/png');
    expect(mimeForName('b.jpeg'), 'image/jpeg');
    expect(mimeForName('c.pdf'), 'application/pdf');
    expect(mimeForName('d.xyz'), 'application/octet-stream');
  });

  testWidgets('AttachmentPreviewRow menampilkan pratinjau dan bisa dihapus',
      (t) async {
    final a = Attachment(
        fileName: 'x.png', mimeType: 'image/png', bytes: _png1);
    final removed = <Attachment>[];
    await t.pumpWidget(_wrap(AttachmentPreviewRow(
      items: [a],
      onRemove: removed.add,
    )));
    await t.pump();
    expect(find.byIcon(Icons.close), findsOneWidget);
    await t.tap(find.byIcon(Icons.close));
    expect(removed, [a]);
    expect(takeUiException(), isNull);
  });

  testWidgets('AttachmentPreviewRow kosong tidak mengambil ruang', (t) async {
    await t.pumpWidget(_wrap(AttachmentPreviewRow(items: const [], onRemove: (_) {})));
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('AttachmentStrip: gambar inline, berkas non-gambar jadi baris',
      (t) async {
    final img = Attachment.fromJson({
      'attachment_id': 'aaaaaaaaaaaaaaaa',
      'file_name': 'shot.png',
      'mime_type': 'image/png',
      'file_size': 100,
      'width': 800,
      'height': 600,
      'image_url': '/api/attachments/aaaaaaaaaaaaaaaa',
    });
    final pdf = Attachment.fromJson({
      'attachment_id': 'bbbbbbbbbbbbbbbb',
      'file_name': 'laporan.pdf',
      'mime_type': 'application/pdf',
      'file_size': 1234,
      'image_url': '/api/attachments/bbbbbbbbbbbbbbbb',
    });
    await t.pumpWidget(_wrap(SizedBox(
      width: 360,
      child: AttachmentStrip(items: [img, pdf]),
    )));
    await t.pump();
    expect(find.text('laporan.pdf'), findsOneWidget);
    expect(find.textContaining('1.2 KB'), findsOneWidget);
    expect(takeUiException(), isNull);
  });

  testWidgets('ImageViewerScreen menampilkan nama dan metadata', (t) async {
    final img = Attachment.fromJson({
      'attachment_id': 'aaaaaaaaaaaaaaaa',
      'file_name': 'diagram.png',
      'mime_type': 'image/png',
      'file_size': 2048,
      'width': 640,
      'height': 480,
      'image_url': '/api/attachments/aaaaaaaaaaaaaaaa',
    }, bytes: _png1);
    await t.pumpWidget(MaterialApp(
      theme: Ag.theme(),
      home: ImageViewerScreen(attachment: img),
    ));
    await t.pump();
    expect(find.text('diagram.png'), findsOneWidget);
    expect(find.textContaining('640×480'), findsOneWidget);
    expect(find.byTooltip('Simpan gambar'), findsOneWidget);
    expect(takeUiException(), isNull);
  });

  test('Bubble membawa lampiran tanpa mengubah isi teks', () {
    final a = Attachment(
        fileName: 'x.png', mimeType: 'image/png', bytes: _png1);
    final b = Bubble(kind: BubbleKind.user, text: 'halo', attachments: [a]);
    expect(b.text, 'halo');
    expect(b.attachments.single.fileName, 'x.png');
  });
}
