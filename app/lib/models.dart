import 'attachment_model.dart';

enum BubbleKind { user, agent, tool, approval, error, notice }

/// Satu potongan percakapan di layar chat.
class Bubble {
  Bubble({
    required this.kind,
    this.text = '',
    this.title = '',
    this.tool = '',
    this.args = const {},
    this.output = '',
    this.risk = 'low',
    this.approvalId = '',
    this.pending = false,
    this.ok = true,
    this.ts,
    this.attachments = const [],
    this.thinking = '',
    this.thinkingSeconds = 0,
    this.tokensIn = 0,
    this.tokensOut = 0,
  });

  final BubbleKind kind;
  String text;
  String title;
  String tool;
  Map<String, dynamic> args;
  String output;
  String risk;
  String approvalId;
  bool pending;
  bool ok;
  DateTime? ts;

  /// Gambar/berkas yang menempel pada pesan ini (user atau agent).
  final List<Attachment> attachments;

  /// Isi "berpikir" (reasoning_content) yang dikirim backend saat stream,
  /// ditampilkan seperti panel Thinking di Claude / DeepSeek.
  String thinking;

  /// Lama proses berpikir (detik) — diisi controller saat thinking selesai.
  int thinkingSeconds;

  /// Token giliran terakhir (v8.4.0) untuk bubble tool: diisi controller dari
  /// event `done` supaya indikator token tampil di bawah output.
  int tokensIn;
  int tokensOut;

  String get argsPreview {
    if (args.isEmpty) return '';
    if (args['cmd'] != null) return args['cmd'].toString();
    if (args['path'] != null) return args['path'].toString();
    if (args['pattern'] != null) return 'cari: ${args['pattern']}';
    return args.entries.map((e) => '${e.key}=${e.value}').join(', ');
  }

  /// Pratinjau beda isi untuk tool yang menulis file.
  /// ponytail: diff baris sederhana (bukan Myers); naik ke `diff_match_patch`
  /// kalau butuh penyorotan intra-baris.
  List<DiffLine> get diffPreview {
    if (tool == 'write_file') {
      final body = (args['content'] ?? '').toString();
      if (body.isEmpty) return const [];
      return _lines(body, '+');
    }
    if (tool == 'edit_file') {
      final oldT = (args['old'] ?? '').toString();
      final newT = (args['new'] ?? '').toString();
      if (oldT.isEmpty && newT.isEmpty) return const [];
      return [..._lines(oldT, '-'), ..._lines(newT, '+')];
    }
    return const [];
  }
}

enum DiffKind { add, del }

class DiffLine {
  DiffLine(this.text, this.kind);
  final String text;
  final DiffKind kind;
}

const _diffCap = 120;

List<DiffLine> _lines(String body, String sign) => body
    .split('\n')
    .take(_diffCap)
    .map((l) => DiffLine(l, sign == '+' ? DiffKind.add : DiffKind.del))
    .toList();

class ChatEvent {
  ChatEvent(this.type, this.data);
  final String type;
  final Map<String, dynamic> data;
}
