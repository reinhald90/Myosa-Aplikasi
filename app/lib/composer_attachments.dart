import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'attachment_model.dart';
import 'myosa_android_bridge.dart';
import 'theme.dart';

/// Hasil dialog lampiran: berkas yang dipilih user.
class PickedAttachment {
  PickedAttachment(this.name, this.mime, this.bytes, {this.localPath = '', this.source = 'upload'});
  final String name;
  final String mime;
  final Uint8List bytes;
  final String localPath;
  final String source;

  Attachment toAttachment() => Attachment(
        fileName: name,
        mimeType: mime,
        bytes: bytes,
        localPath: localPath,
        source: source,
      );
}

const _imageMimes = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
  'gif': 'image/gif',
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/plain',
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'm4a': 'audio/mp4',
  'mp4': 'video/mp4',
};

String mimeForName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return _imageMimes[ext] ?? 'application/octet-stream';
}

/// Dialog pilihan sumber lampiran: galeri/berkas, kamera, screenshot.
class AttachSheet extends StatelessWidget {
  const AttachSheet({super.key, this.onScreenshot});
  final VoidCallback? onScreenshot;

  static Future<PickedAttachment?> show(BuildContext ctx, {VoidCallback? onScreenshot}) {
    return showModalBottomSheet<PickedAttachment>(
      context: ctx,
      backgroundColor: Ag.bgRaised,
      builder: (_) => AttachSheet(onScreenshot: onScreenshot),
    );
  }

  Future<void> _gallery(BuildContext ctx, {bool anyType = false}) async {
    final res = await FilePicker.platform.pickFiles(
      type: anyType ? FileType.any : FileType.custom,
      allowedExtensions: anyType ? null : _imageMimes.keys.toList(),
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    Uint8List? data = f.bytes;
    if (data == null && f.path != null) data = await File(f.path!).readAsBytes();
    if (data == null || !ctx.mounted) return;
    Navigator.of(ctx).pop(PickedAttachment(f.name, mimeForName(f.name), data,
        localPath: f.path ?? ''));
  }

  Future<void> _camera(BuildContext ctx) async {
    // Kamera Android lewat jembatan native: butuh izin CAMERA saat dipakai.
    final granted = await MyosaAndroidBridge.instance
        .requestPermission('android.permission.CAMERA');
    if (!ctx.mounted) return;
    if (!granted) {
      ScaffoldMessenger.of(ctx)
          .showSnackBar(const SnackBar(content: Text('Izin kamera ditolak')));
      return;
    }
    final r = await MyosaAndroidBridge.instance.camera();
    if (!ctx.mounted) return;
    if (!r.ok) {
      ScaffoldMessenger.of(ctx)
          .showSnackBar(SnackBar(content: Text('Kamera: ${r.error ?? 'gagal'}')));
      return;
    }
    final path = (r.data['path'] ?? '').toString();
    if (path.isEmpty) {
      ScaffoldMessenger.of(ctx)
          .showSnackBar(const SnackBar(content: Text('Tidak ada file foto')));
      return;
    }
    final f = File(path);
    final bytes = await f.readAsBytes();
    if (!ctx.mounted) return;
    Navigator.of(ctx).pop(PickedAttachment(f.uri.pathSegments.last, mimeForName(path), bytes,
        localPath: path, source: 'camera'));
  }

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String label, String desc, VoidCallback? onTap) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 20, color: onTap == null ? Ag.dimmer : Ag.violet),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: TextStyle(
                              fontSize: 13,
                              color: onTap == null ? Ag.dimmer : Ag.text,
                              fontWeight: FontWeight.w600)),
                      Text(desc, style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('KIRIM LAMPIRAN',
                  style: TextStyle(fontSize: 10, letterSpacing: 1.1, color: Ag.dimmer)),
            ),
          ),
          item(Icons.photo_library_outlined, 'Galeri / berkas',
              'Gambar, PDF, teks, audio (dipilih lewat sistem)', () => _gallery(context)),
          item(Icons.photo_camera_outlined, 'Kamera',
              'Ambil foto lewat aplikasi kamera Android', () => _camera(context)),
          item(Icons.video_library_outlined, 'Video & media lain',
              'Video MP4, audio, PDF, teks — dipilih lewat sistem',
              () => _gallery(context, anyType: true)),
          item(Icons.screenshot_monitor, 'Screenshot layar',
              onScreenshot == null
                  ? 'Belum tersedia di versi ini'
                  : 'Tangkap layar (butuh persetujuan Android)',
              onScreenshot == null
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      onScreenshot!.call();
                    }),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

/// Deretan pratinjau lampiran sebelum dikirim, masing-masing bisa dihapus.
class AttachmentPreviewRow extends StatelessWidget {
  const AttachmentPreviewRow({
    super.key,
    required this.items,
    required this.onRemove,
  });

  final List<Attachment> items;
  final void Function(Attachment) onRemove;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final a = items[i];
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 78,
                height: 66,
                decoration: BoxDecoration(
                  color: Ag.field,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Ag.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: a.isImage
                    ? Image.memory(a.bytes, fit: BoxFit.cover, gaplessPlayback: true,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined, color: Ag.dimmer))
                    : Center(
                        child: Icon(
                          a.mimeType == 'application/pdf'
                              ? Icons.picture_as_pdf_outlined
                              : Icons.insert_drive_file_outlined,
                          color: Ag.dim,
                        ),
                      ),
              ),
              Positioned(
                right: -6,
                top: -6,
                child: InkWell(
                  onTap: () => onRemove(a),
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: const BoxDecoration(
                        color: Ag.panelHi, shape: BoxShape.circle,
                        border: Border.fromBorderSide(BorderSide(color: Ag.lineHi))),
                    child: const Icon(Icons.close, size: 13, color: Ag.text),
                  ),
                ),
              ),
              Positioned(
                left: 4,
                bottom: 4,
                right: 4,
                child: Text(
                  a.sizeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 8.5, color: Ag.text,
                      shadows: [Shadow(color: Colors.black, blurRadius: 3)]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
