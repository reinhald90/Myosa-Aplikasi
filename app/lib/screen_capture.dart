import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'composer_attachments.dart';
import 'myosa_android_bridge.dart';
import 'theme.dart';

/// Alur screenshot layar yang jujur dan terkendali:
///
///  1. Android menampilkan dialog persetujuannya (wajib, tidak bisa dilewati).
///  2. Selama proyeksi aktif ada notifikasi berjalan di HP + bilah merah
///     di aplikasi dengan tombol Stop.
///  3. Satu frame diambil, lalu ditampilkan sebagai pratinjau.
///  4. User memilih Kirim ke chat, Lampirkan ke draft, Ambil ulang, atau Batal.
///  5. Proyeksi dihentikan setelah frame didapat (tidak terus merekam).
///
/// Konten berflag FLAG_SECURE (mis. layar bank) akan hitam: itu batasan
/// Android dan tidak diakali di sini.
class ScreenCaptureFlow extends ChangeNotifier {
  ScreenCaptureFlow._();
  static final ScreenCaptureFlow instance = ScreenCaptureFlow._();

  bool active = false;
  bool capturing = false;
  String error = '';

  Future<bool> start(BuildContext context) async {
    error = '';
    final perm = await MyosaAndroidBridge.instance.screenshotStart();
    final ok = perm.data['ok'] == true;
    if (!ok) {
      if (perm.data['cancelled'] == true || (perm.error ?? '').contains('dibatalkan')) {
        error = 'Persetujuan screenshot dibatalkan';
      } else {
        error = perm.error ?? 'Screen capture tidak bisa dimulai';
      }
      active = false;
      notifyListeners();
      return false;
    }
    active = true;
    notifyListeners();
    return true;
  }

  Future<void> stop() async {
    await MyosaAndroidBridge.instance.screenshotStop();
    active = false;
    notifyListeners();
  }

  /// Ambil satu frame. Mengembalikan lampiran siap pratinjau, atau null.
  Future<PickedAttachment?> capture() async {
    if (!active) {
      error = 'Screen capture belum aktif';
      notifyListeners();
      return null;
    }
    capturing = true;
    error = '';
    notifyListeners();
    try {
      final r = await MyosaAndroidBridge.instance.screenshotCapture();
      if (r.data['ok'] != true) {
        error = r.error ??
            (r.data['error'] ?? 'gagal menangkap layar').toString();
        return null;
      }
      final path = (r.data['path'] ?? '').toString();
      final f = File(path);
      if (!await f.exists()) {
        error = 'File screenshot tidak ditemukan';
        return null;
      }
      final Uint8List bytes = await f.readAsBytes();
      return PickedAttachment(
        'myosa-screenshot-${DateTime.now().millisecondsSinceEpoch}.png',
        'image/png',
        bytes,
        localPath: path,
        source: 'screenshot',
      );
    } finally {
      // Proyeksi tidak dibiarkan menyala setelah frame didapat.
      await stop();
      capturing = false;
      notifyListeners();
    }
  }
}

/// Dialog pratinjau screenshot: kirim, lampirkan ke draft, ambil ulang, batal.
class ScreenshotPreviewDialog extends StatelessWidget {
  const ScreenshotPreviewDialog({
    super.key,
    required this.image,
    required this.onRetake,
  });

  final PickedAttachment image;
  final Future<PickedAttachment?> Function() onRetake;

  static Future<String?> show(
    BuildContext context, {
    required PickedAttachment image,
    required Future<PickedAttachment?> Function() onRetake,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ScreenshotPreviewDialog(image: image, onRetake: onRetake),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Ag.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      title: const Text('Pratinjau screenshot',
          style: TextStyle(fontSize: 14, color: Ag.text)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(image.bytes,
                fit: BoxFit.contain, gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox(
                    height: 120,
                    child: Center(
                        child: Text('Gambar tidak bisa dibaca',
                            style: TextStyle(color: Ag.dimmer))))),
          ),
          const SizedBox(height: 8),
          Text('${(image.bytes.length / 1024).toStringAsFixed(0)} KB · PNG',
              style: const TextStyle(fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer)),
          const SizedBox(height: 4),
          const Text(
            'Konten yang dilindungi Android (mis. layar bank) akan tampil hitam.',
            style: TextStyle(fontSize: 10.5, color: Ag.dimmer),
          ),
        ],
      ),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 'retake'),
          child: const Text('Ambil ulang', style: TextStyle(color: Ag.dim)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'attach'),
          child: const Text('Lampirkan', style: TextStyle(color: Ag.violet)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, 'send'),
          child: const Text('Kirim ke chat', style: TextStyle(color: Ag.violet)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Batal', style: TextStyle(color: Ag.danger)),
        ),
      ],
    );
  }
}

/// Bilah status saat screen capture aktif: indikator jujur + tombol Stop.
class CaptureActiveBar extends StatelessWidget {
  const CaptureActiveBar({super.key, required this.capturing, required this.onStop});
  final bool capturing;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Ag.danger.withOpacity(.12),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Ag.danger.withOpacity(.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(color: Ag.danger, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              capturing ? 'Menangkap layar…' : 'Screen capture aktif: layar bisa ditangkap',
              style: const TextStyle(fontSize: 11, color: Ag.text),
            ),
          ),
          InkWell(
            onTap: onStop,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text('Stop',
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600, color: Ag.danger)),
            ),
          ),
        ],
      ),
    );
  }
}
