import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mode tampilan percakapan Myosa (v5.0.0).
///
///  * [native] : Native Chat — teks bersih, markdown, blok kode, tool ringkas.
///  * [rich]   : Rich Chat — kartu artifact, gambar, tabel, detail eksekusi.
///  * [auto]   : pilih otomatis per pesan sesuai isinya.
enum ChatMode { native, rich, auto }

extension ChatModeLabel on ChatMode {
  String get label => switch (this) {
        ChatMode.native => 'Native Chat',
        ChatMode.rich => 'Rich Chat',
        ChatMode.auto => 'Auto Mode',
      };

  String get desc => switch (this) {
        ChatMode.native =>
          'Teks bersih, markdown, blok kode. Tool tampil satu baris ringkas.',
        ChatMode.rich =>
          'Kartu artifact, pratinjau gambar, tabel, detail eksekusi, approval kaya.',
        ChatMode.auto =>
          'Pilih tampilan otomatis sesuai isi tiap pesan (teks, kode, tool, gambar, artifact).',
      };

  String get key => switch (this) {
        ChatMode.native => 'native',
        ChatMode.rich => 'rich',
        ChatMode.auto => 'auto',
      };
}

ChatMode chatModeFromKey(String? k) => switch (k) {
      'native' => ChatMode.native,
      'rich' => ChatMode.rich,
      _ => ChatMode.auto,
    };

/// Penyimpanan preferensi mode tampilan (persisten, tanpa restart aplikasi).
class ChatModeStore extends ChangeNotifier {
  ChatModeStore._();
  static final ChatModeStore instance = ChatModeStore._();

  static const _prefKey = 'myosa.chatMode';
  ChatMode _mode = ChatMode.auto;

  ChatMode get mode => _mode;

  /// Muat dari SharedPreferences (dipanggil saat aplikasi mulai).
  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = chatModeFromKey(p.getString(_prefKey));
      if (v != _mode) {
        _mode = v;
        notifyListeners();
      }
    } catch (_) {
      // platform tanpa SharedPreferences: biarkan bawaan (auto)
    }
  }

  /// Simpan & terapkan segera ke semua percakapan (tanpa restart).
  Future<void> set(ChatMode m) async {
    if (m == _mode) return;
    _mode = m;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefKey, m.key);
    } catch (_) {}
  }
}

/// Resolver Auto Mode: tentukan renderer per pesan dari isi (bukan tebakan UI).
///
/// Mengembalikan true bila pesan layak ditampilkan sebagai **Rich**.
/// Aturannya sengaja konservatif: teks biasa tetap Native agar tidak semua
/// jawaban berubah jadi kartu.
bool autoWantsRich({
  required String kind,
  required String text,
  bool hasAttachments = false,
  bool hasApproval = false,
  bool hasDiff = false,
  bool isError = false,
}) {
  if (hasApproval || kind == 'approval') return true;
  if (hasAttachments) return true;
  if (hasDiff) return true;
  if (isError && text.trim().length > 160) return true;
  final t = text;
  // blok kode / artifact
  if (RegExp(r'```').hasMatch(t)) return true;
  // tabel markdown (baris header + pemisah)
  if (RegExp(r'^\s*\|.*\|\s*$[\r\n]+\s*\|?\s*:?-{2,}', multiLine: true).hasMatch(t)) return true;
  // gambar markdown
  if (RegExp(r'!\[[^\]]*\]\([^)]+\)').hasMatch(t) || t.contains('![')) return true;
  // link file artifact
  if (RegExp(r'(artifact|file dibuat|saved to|ditulis ke)\b', caseSensitive: false).hasMatch(t)) {
    return true;
  }
  return false;
}

/// Jenis konten pesan (hasil Content Parser) untuk ditampilkan.
enum ChatBlockKind { text, code, table, image, artifact, tool, approval, error }

/// Satu blok hasil parsing konten (data netral, BUKAN widget).
class ChatBlock {
  const ChatBlock(this.kind, {this.text = '', this.lang = '', this.data = const {}});
  final ChatBlockKind kind;
  final String text;
  final String lang;
  final Map<String, dynamic> data;
}

/// Parser konten markdown menjadi blok netral — dipakai Native & Rich.
///
/// Tidak menyimpan apa pun ke riwayat: murni turunan dari teks pesan sehingga
/// pesan yang sama bisa dirender ulang dalam mode berbeda.
class ContentParser {
  static final _fence = RegExp(r'```([A-Za-z0-9_+#.-]*)\s*\n(.*?)```', dotAll: true);
  static final _tableSep = RegExp(r'^\s*\|?\s*:?-{2,}', multiLine: true);
  static final _img = RegExp(r'!\[([^\]]*)\]\(([^)]+)\)');

  static List<ChatBlock> parse(String text) {
    final out = <ChatBlock>[];
    var cursor = 0;
    for (final m in _fence.allMatches(text)) {
      if (m.start > cursor) {
        _addTextBlocks(out, text.substring(cursor, m.start));
      }
      final lang = (m.group(1) ?? '').trim().toLowerCase();
      final code = (m.group(2) ?? '').trimRight();
      if (code.trim().isNotEmpty) {
        out.add(ChatBlock(ChatBlockKind.code, text: code, lang: lang));
      }
      cursor = m.end;
    }
    if (cursor < text.length) _addTextBlocks(out, text.substring(cursor));
    return out;
  }

  static void _addTextBlocks(List<ChatBlock> out, String chunk) {
    final trimmed = chunk.trim();
    if (trimmed.isEmpty) return;
    // gambar markdown: pisahkan dulu, sisanya boleh jadi tabel/teks
    if (trimmed.contains('![')) {
      final imgs = _img.allMatches(trimmed).toList();
      if (imgs.isNotEmpty) {
        for (final im in imgs) {
          out.add(ChatBlock(ChatBlockKind.image,
              text: im.group(1) ?? '', data: {'url': im.group(2) ?? ''}));
        }
        final rest = trimmed.replaceAll(_img, '').trim();
        if (rest.isNotEmpty) _addTextBlocks(out, rest);
        return;
      }
    }
    // tabel: ada pemisah |---|
    if (_tableSep.hasMatch(trimmed) && trimmed.contains('|')) {
      final rows = <List<String>>[];
      for (final line in trimmed.split('\n')) {
        final l = line.trim();
        if (!l.contains('|')) continue;
        if (RegExp(r'^\|?\s*:?-{2,}').hasMatch(l)) continue;
        final cells = l.replaceAll(RegExp(r'^\||\|$'), '').split('|').map((e) => e.trim()).toList();
        if (cells.isNotEmpty) rows.add(cells);
      }
      if (rows.length >= 2) {
        out.add(ChatBlock(ChatBlockKind.table, data: {'rows': rows}));
        return;
      }
    }
    // gambar markdown
    final imgs = _img.allMatches(trimmed).toList();
    if (imgs.isNotEmpty) {
      for (final im in imgs) {
        out.add(ChatBlock(ChatBlockKind.image,
            text: im.group(1) ?? '', data: {'url': im.group(2) ?? ''}));
      }
      final rest = trimmed.replaceAll(_img, '').trim();
      if (rest.isNotEmpty) out.add(ChatBlock(ChatBlockKind.text, text: rest));
      return;
    }
    out.add(ChatBlock(ChatBlockKind.text, text: trimmed));
  }
}
