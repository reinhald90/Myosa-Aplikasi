import 'dart:typed_data';

/// Status satu lampiran selama siklus kirim.
enum UploadStatus { pending, uploading, uploaded, failed, cancelled }

/// Lampiran gambar/berkas yang terhubung ke satu pesan chat.
///
/// Server menyimpan file aslinya di attachment store (bukan Base64 di riwayat);
/// aplikasi hanya menyimpan metadata + URL aman yang butuh token.
class Attachment {
  Attachment({
    required this.fileName,
    required this.mimeType,
    required this.bytes,
    this.localPath = '',
    this.source = 'upload',
  });

  final String fileName;
  String mimeType;
  final Uint8List bytes;

  /// Path lokal (galeri/kamera) untuk pratinjau sebelum dikirim.
  final String localPath;
  final String source; // upload | camera | screenshot | tool

  // Diisi server setelah upload berhasil.
  String id = '';
  int size = 0;
  int width = 0;
  int height = 0;
  bool hasThumb = false;
  String imageUrl = '';
  String? thumbnailUrl;
  double createdAt = 0;

  UploadStatus status = UploadStatus.pending;
  double progress = 0;
  String error = '';
  int attempts = 0;

  bool get isImage => mimeType.startsWith('image/');
  bool get ready => status == UploadStatus.uploaded && id.isNotEmpty;
  bool get busy =>
      status == UploadStatus.uploading || status == UploadStatus.pending;

  String get sizeLabel {
    final b = size > 0 ? size : bytes.length;
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / 1048576).toStringAsFixed(1)} MB';
  }

  /// Dari metadata server (`attachment` di jawaban upload / detail sesi).
  static Attachment fromJson(Map<String, dynamic> j, {Uint8List? bytes}) {
    final a = Attachment(
      fileName: (j['file_name'] ?? 'lampiran').toString(),
      mimeType: (j['mime_type'] ?? 'application/octet-stream').toString(),
      bytes: bytes ?? Uint8List(0),
    );
    a.id = (j['attachment_id'] ?? '').toString();
    a.size = (j['file_size'] as num?)?.toInt() ?? 0;
    a.width = (j['width'] as num?)?.toInt() ?? 0;
    a.height = (j['height'] as num?)?.toInt() ?? 0;
    a.hasThumb = j['has_thumb'] == true;
    a.imageUrl = (j['image_url'] ?? (a.id.isEmpty ? '' : '/api/attachments/${a.id}')).toString();
    a.thumbnailUrl = j['thumbnail_url']?.toString();
    a.createdAt = (j['created_at'] as num?)?.toDouble() ?? 0;
    a.status = a.id.isEmpty ? UploadStatus.pending : UploadStatus.uploaded;
    a.progress = a.status == UploadStatus.uploaded ? 1 : 0;
    return a;
  }

  /// Metadata ringkas untuk dikirim lewat WebSocket / disimpan di riwayat.
  Map<String, dynamic> toMeta() => {
        'attachment_id': id,
        'file_name': fileName,
        'mime_type': mimeType,
        'file_size': size,
        'width': width,
        'height': height,
        'has_thumb': hasThumb,
        'created_at': createdAt,
        'image_url': imageUrl,
        'thumbnail_url': thumbnailUrl,
      };
}
