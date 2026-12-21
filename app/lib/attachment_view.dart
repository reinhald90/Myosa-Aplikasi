import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'attachment_model.dart';
import 'theme.dart';

/// Gambar satu lampiran: pratinjau lokal bila sudah ada, kalau tidak
/// diambil dari server dengan token (Image.network + header).
class AttachmentImage extends StatelessWidget {
  const AttachmentImage(
    this.a, {
    super.key,
    this.height = 180,
    this.fit = BoxFit.cover,
    this.placeholderOnly = false,
  });

  final Attachment a;
  final double height;
  final BoxFit fit;

  /// Saat pratinjau kecil: pakai thumbnail bila tersedia.
  final bool placeholderOnly;

  @override
  Widget build(BuildContext context) {
    if (a.bytes.isNotEmpty && a.isImage) {
      return Image.memory(a.bytes,
          height: height, width: double.infinity, fit: fit, gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _errorBox('Gambar tidak bisa dibaca'));
    }
    final path = placeholderOnly && (a.thumbnailUrl?.isNotEmpty ?? false)
        ? a.thumbnailUrl!
        : (a.imageUrl.isNotEmpty ? a.imageUrl : a.thumbnailUrl ?? '');
    if (path.isEmpty) return _errorBox('Lampiran belum tersedia');
    return Image.network(
      Api.instance.attachmentUrl(path),
      height: height,
      width: double.infinity,
      fit: fit,
      headers: Api.instance.imageHeaders,
      loadingBuilder: (c, child, p) => p == null
          ? child
          : Container(
              height: height,
              alignment: Alignment.center,
              color: Ag.field,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Ag.violet,
                  value: p.expectedTotalBytes == null
                      ? null
                      : p.cumulativeBytesLoaded / p.expectedTotalBytes!,
                ),
              ),
            ),
      errorBuilder: (_, __, ___) => _errorBox('Gambar gagal dimuat'),
    );
  }

  Widget _errorBox(String msg) => Container(
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Ag.field,
          border: Border.all(color: Ag.line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined, size: 22, color: Ag.dimmer),
            const SizedBox(height: 6),
            Text(msg, style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
          ],
        ),
      );
}

/// Viewer layar penuh: zoom (double tap / pinch), pan, dan simpan ke folder
/// aplikasi hanya setelah user menekan tombol simpan.
class ImageViewerScreen extends StatefulWidget {
  const ImageViewerScreen({super.key, required this.attachment});

  final Attachment attachment;

  @override
  State<ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<ImageViewerScreen> {
  final _zoom = TransformationController();
  bool _saving = false;
  String _savedTo = '';

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final a = widget.attachment;
    setState(() {
      _saving = true;
      _savedTo = '';
    });
    try {
      Uint8List data;
      if (a.bytes.isNotEmpty) {
        data = a.bytes;
      } else {
        final url = Api.instance.attachmentUrl(a.imageUrl.isNotEmpty ? a.imageUrl : a.thumbnailUrl ?? '');
        final r = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 2));
        if (r.statusCode >= 400) throw 'HTTP ${r.statusCode}';
        data = r.bodyBytes;
      }
      final dir = await getApplicationDocumentsDirectory();
      final ext = a.fileName.contains('.') ? a.fileName.split('.').last : 'bin';
      final name = 'myosa-${DateTime.now().millisecondsSinceEpoch}.$ext';
      final out = File('${dir.path}/$name');
      await out.writeAsBytes(data);
      if (!mounted) return;
      setState(() => _savedTo = out.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Ag.text,
        title: Text(a.fileName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Ag.text)),
        actions: [
          IconButton(
            onPressed: _saving ? null : _save,
            tooltip: 'Simpan gambar',
            icon: _saving
                ? const SizedBox(
                    width: 16, height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Ag.text))
                : const Icon(Icons.download_outlined, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: InteractiveViewer(
              transformationController: _zoom,
              minScale: 1,
              maxScale: 6,
              child: Center(
                child: GestureDetector(
                  onDoubleTap: () {
                    _zoom.value = _zoom.value.isIdentity()
                        ? (Matrix4.identity()..scale(2.5))
                        : Matrix4.identity();
                  },
                  child: AttachmentImage(a, height: double.infinity, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            color: Colors.black,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${a.mimeType} · ${a.sizeLabel}'
                  '${a.width > 0 ? ' · ${a.width}×${a.height}' : ''}',
                  style: const TextStyle(fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer),
                ),
                if (_savedTo.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('Tersimpan: $_savedTo',
                      style: const TextStyle(fontSize: 10.5, color: Ag.sage)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Grid lampiran kecil di dalam bubble pesan.
class AttachmentStrip extends StatelessWidget {
  const AttachmentStrip({super.key, required this.items, this.maxHeight = 180});

  final List<Attachment> items;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final imgs = items.where((a) => a.isImage).toList();
    final others = items.where((a) => !a.isImage).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (imgs.isNotEmpty)
          LayoutBuilder(builder: (ctx, box) {
            final w = box.maxWidth;
            if (imgs.length == 1) {
              final h = _singleHeight(imgs.first, w);
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => _open(ctx, imgs.first),
                    child: AttachmentImage(imgs.first, height: h),
                  ),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: imgs
                    .map((a) => SizedBox(
                          width: (w - 4) / 2,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              onTap: () => _open(ctx, a),
                              child: AttachmentImage(a, height: (w - 4) / 2 * .7),
                            ),
                          ),
                        ))
                    .toList(),
              ),
            );
          }),
        ...others.map((a) => Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: Ag.field,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: Ag.line),
              ),
              child: Row(
                children: [
                  Icon(_iconFor(a.mimeType), size: 15, color: Ag.dim),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(a.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: Ag.text)),
                  ),
                  Text(a.sizeLabel,
                      style: const TextStyle(fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
                ],
              ),
            )),
      ],
    );
  }

  /// Tinggi gambar tunggal mengikuti rasio asli, dibatasi supaya chat rapi.
  double _singleHeight(Attachment a, double width) {
    if (a.width > 0 && a.height > 0) {
      final h = width * a.height / a.width;
      return h.clamp(90.0, maxHeight);
    }
    return maxHeight * .75;
  }

  static IconData _iconFor(String mime) {
    if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
    if (mime.startsWith('audio/')) return Icons.audiotrack_outlined;
    if (mime.startsWith('video/')) return Icons.videocam_outlined;
    return Icons.insert_drive_file_outlined;
  }

  void _open(BuildContext ctx, Attachment a) {
    Navigator.of(ctx).push(MaterialPageRoute(
      builder: (_) => ImageViewerScreen(attachment: a),
    ));
  }
}
