import 'api.dart';

/// Ringkasan satu percakapan dari backend (`/api/sessions`).
class ChatSummary {
  const ChatSummary({
    required this.id,
    required this.title,
    required this.preview,
    required this.messages,
    required this.updated,
    required this.mode,
    this.hasImage = false,
  });

  final String id;
  final String title;
  final String preview;
  final int messages;
  final DateTime updated;
  final String mode;

  /// True bila percakapan ini punya lampiran gambar.
  final bool hasImage;

  static ChatSummary fromJson(Map<String, dynamic> j) => ChatSummary(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? 'Percakapan').toString(),
        preview: (j['preview'] ?? '').toString(),
        messages: (j['messages'] as num?)?.toInt() ?? 0,
        updated: DateTime.fromMillisecondsSinceEpoch(
            ((j['updated'] as num?)?.toDouble() ?? 0) * 1000 ~/ 1),
        mode: (j['mode'] ?? 'dev').toString(),
        hasImage: j['has_image'] == true,
      );

  String get when {
    final d = updated;
    final now = DateTime.now();
    final diff = now.difference(d);
    if (diff.inMinutes < 1) return 'baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt';
    if (diff.inHours < 24) return '${diff.inHours} jam';
    if (diff.inDays < 7) return '${diff.inDays} hr';
    return '${d.day}/${d.month}';
  }
}

/// Satu pesan dalam percakapan yang dibuka.
class ChatMessage {
  const ChatMessage(this.role, this.content, {this.attachments = const []});
  final String role;
  final String content;

  /// Metadata lampiran dari server (gambar menempel pada pesan ini).
  final List<Map<String, dynamic>> attachments;

  bool get isUser => role == 'user';

  static ChatMessage fromJson(Map<String, dynamic> j) => ChatMessage(
        (j['role'] ?? '').toString(),
        (j['content'] ?? '').toString(),
        attachments: ((j['attachments'] as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList(),
      );
}

/// Klien riwayat percakapan (backend nyata, bukan data sementara).
class HistoryApi {
  HistoryApi._();
  static final HistoryApi instance = HistoryApi._();

  Future<List<ChatSummary>> list({String query = ''}) async {
    final r = await Api.instance.get('/api/sessions', {
      'q': query,
      'limit': '100',
    });
    return (r['sessions'] as List? ?? [])
        .map((e) => ChatSummary.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<String> create() async {
    final r = await Api.instance.post('/api/sessions', {});
    return (r['id'] ?? '').toString();
  }

  Future<Map<String, dynamic>> open(String id) =>
      Api.instance.get('/api/sessions/${Uri.encodeComponent(id)}');

  Future<void> rename(String id, String title) => Api.instance.patch(
      '/api/sessions/${Uri.encodeComponent(id)}?title=${Uri.encodeQueryComponent(title)}');

  Future<bool> delete(String id) async {
    final r = await Api.instance.delete('/api/sessions/${Uri.encodeComponent(id)}');
    return r['deleted'] == true;
  }

  Future<String> export(String id) async {
    final r = await Api.instance.post('/api/chat/export', {'session_id': id});
    return (r['path'] ?? '').toString();
  }
}
