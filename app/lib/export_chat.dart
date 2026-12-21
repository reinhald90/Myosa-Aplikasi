import 'package:flutter/services.dart';

import 'models.dart';

/// Menyusun transkrip percakapan menjadi Markdown siap simpan/bagikan.
///
/// Struktur: judul + metadata, lalu tiap percakapan sebagai bagian dengan
/// label peran. Argumen tool dimasukkan ke blok kode agar tetap terbaca
/// saat dibuka di editor lain.
class ChatExporter {
  const ChatExporter._();

  static const _peran = {
    BubbleKind.user: 'Pengguna',
    BubbleKind.agent: 'Myosa',
    BubbleKind.tool: 'Perintah',
    BubbleKind.approval: 'Izin',
    BubbleKind.error: 'Galat',
    BubbleKind.notice: 'Catatan',
  };

  /// Markdown lengkap dari daftar bubble.
  static String toMarkdown(
    List<Bubble> bubbles, {
    String title = 'Percakapan',
    String model = '',
    DateTime? at,
  }) {
    final t = at ?? DateTime.now();
    final buf = StringBuffer()
      ..writeln('# $title')
      ..writeln();

    final meta = <String>[
      'Diekspor: ${_stamp(t)}',
      if (model.isNotEmpty) 'Model: `$model`',
      'Pesan: ${bubbles.length}',
    ];
    buf.writeln(meta.map((e) => '- $e').join('\n'));
    buf.writeln();
    buf.writeln('---');
    buf.writeln();

    for (final b in bubbles) {
      final label = _peran[b.kind] ?? 'Pesan';
      if (b.kind == BubbleKind.tool) {
        buf.writeln('### ⚙ $label · `${b.tool}`');
        if (b.argsPreview.isNotEmpty) {
          buf.writeln('```');
          buf.writeln(b.argsPreview);
          buf.writeln('```');
        }
        if (b.output.isNotEmpty) {
          buf.writeln('**Keluaran**');
          buf.writeln('```');
          buf.writeln(b.output);
          buf.writeln('```');
        }
        buf.writeln();
        continue;
      }
      if (b.kind == BubbleKind.notice) continue;

      buf.writeln('### $label');
      if (b.text.trim().isNotEmpty) buf.writeln(b.text.trim());
      for (final a in b.attachments) {
        final name = a.fileName.isEmpty ? 'lampiran' : a.fileName;
        buf.writeln();
        buf.writeln('> 📎 $name');
      }
      buf.writeln();
    }

    buf.writeln('---');
    buf.writeln('_Diekspor dari Myosa App_');
    return buf.toString();
  }

  /// Nama berkas aman untuk judul percakapan.
  static String fileName(String title) {
    // Trim dulu: judul berisi spasi saja harus jadi "percakapan", bukan "-".
    var bersih = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
    bersih = bersih.replaceAll(RegExp(r'\s+'), '-');
    bersih = bersih.replaceAll(RegExp(r'^-+|-+$'), '');
    final dasar = bersih.isEmpty ? 'percakapan' : bersih;
    final cap = dasar.length > 48 ? dasar.substring(0, 48) : dasar;
    return '$cap.md';
  }

  /// Salin transkrip ke clipboard.
  static Future<void> copy(List<Bubble> bubbles,
      {String title = 'Percakapan', String model = ''}) async {
    await Clipboard.setData(ClipboardData(
        text: toMarkdown(bubbles, title: title, model: model)));
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
