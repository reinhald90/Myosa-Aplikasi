import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'attachment_model.dart';
import 'history_models.dart';
import 'models.dart';
import 'notif_service.dart';

enum ConnState { idle, connecting, online, offline, error }

/// Menjaga koneksi WebSocket dan menerjemahkan event backend jadi daftar bubble.
class ChatController extends ChangeNotifier {
  final List<Bubble> bubbles = [];
  ConnState state = ConnState.idle;
  String statusText = 'Belum terhubung';
  String workdir = '';
  bool busy = false;
  int steps = 0;
  double elapsed = 0;

  /// Token giliran terakhir (dilaporkan provider lewat event `done`).
  int tokensIn = 0;
  int tokensOut = 0;
  int get tokensTotal => tokensIn + tokensOut;

  /// Waktu selesai giliran terakhir (dipakai ringkasan "selesai dalam …").
  DateTime? lastDoneAt;

  /// Pesan yang sedang dikirim (untuk indikator "berpikir" + timer).
  DateTime? turnStartedAt;

  /// Event lampiran terakhir dari server (dipakai UI untuk notifikasi).
  Map<String, dynamic>? lastAttachmentEvent;

  /// True selama perangkat (tab HP) melaporkan kendali aktif.
  ///
  /// Diisi oleh RootShell dari DeviceService.controlling sehingga Dynamic
  /// Island tetap tampil walau bubble tool phone belum datang dari server.
  bool phoneControl = false;

  /// Kapan kendali HP terakhir terlihat aktif (untuk masa tenggang island).
  DateTime? phoneControlSeenAt;

  /// True bila kendali baru saja berakhir (<= grace) — island menunggu sebentar
  /// supaya tidak berkedip di antara dua aksi, lalu hilang.
  bool phoneRecentlyControlled(Duration grace) {
    final t = phoneControlSeenAt;
    if (t == null) return false;
    return DateTime.now().difference(t) <= grace;
  }

  /// Paksa matikan penanda kendali (dipanggil saat giliran selesai / Stop).
  void clearPhoneControl() {
    if (!phoneControl && phoneAction.isEmpty && phoneHistory.isEmpty) return;
    phoneControl = false;
    phoneAction = '';
    phoneHistory.clear();
    phoneControlSeenAt = null;
    notifyListeners();
  }

  /// Aksi terakhir yang dilaporkan perangkat (mis. "tap 540,1200").
  String phoneAction = '';

  /// Riwayat aksi dari perangkat (terbaru dulu).
  final List<String> phoneHistory = [];

  /// Dipanggil RootShell saat DeviceService melaporkan status baru.
  void setPhoneControl(bool active, {String action = ''}) {
    final changed = phoneControl != active ||
        (action.isNotEmpty && action != phoneAction);
    phoneControl = active;
    if (active) phoneControlSeenAt = DateTime.now();
    if (action.isNotEmpty) {
      phoneAction = action;
      if (!phoneHistory.contains(action)) {
        phoneHistory.insert(0, action);
        if (phoneHistory.length > 4) phoneHistory.removeLast();
      }
    }
    if (!active) phoneAction = '';
    if (changed) notifyListeners();
  }

  /// Antrean kirim yang sedang mengunggah lampiran (bisa dibatalkan).
  Bubble? uploading;
  bool _cancelUpload = false;

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _retry;

  /// Bubble agent yang sedang menampung aliran "berpikir" (reasoning_content).
  Bubble? _thinkingBubble;
  DateTime? _thinkingStart;

  /// Tambahkan potongan teks berpikir ke bubble agent yang sedang aktif.
  /// Kalau belum ada (atau jawaban sudah mulai), buat bubble agent baru
  /// dengan teks kosong + thinking terisi — UI menampilkannya sebagai panel
  /// "Thinking" ala Claude/DeepSeek.
  void _addThinking(String chunk) {
    final b = _thinkingBubble;
    if (b != null && bubbles.isNotEmpty && identical(bubbles.last, b)) {
      b.thinking += chunk;
      b.thinkingSeconds =
          DateTime.now().difference(_thinkingStart ?? DateTime.now()).inSeconds;
      notifyListeners();
      return;
    }
    _thinkingStart = DateTime.now();
    final nb = Bubble(
      kind: BubbleKind.agent,
      text: '',
      thinking: chunk,
      ts: DateTime.now(),
      pending: true,
    );
    _thinkingBubble = nb;
    bubbles.add(nb);
    notifyListeners();
  }

  /// Tandai proses berpikir selesai (dipanggil saat delta jawaban / tool / done).
  void _endThinking() {
    final b = _thinkingBubble;
    if (b == null) return;
    if (_thinkingStart != null) {
      final secs = DateTime.now().difference(_thinkingStart!).inSeconds;
      b.thinkingSeconds = secs < 1 ? 1 : secs;
    }
    _thinkingBubble = null;
    _thinkingStart = null;
  }

  void _add(Bubble b) {
    bubbles.add(b);
    notifyListeners();
  }

  /// Tambah bubble dari luar (mis. hasil perintah garis miring /slash).
  void addBubble(Bubble b) => _add(b);

  void _setState(ConnState s, String text) {
    state = s;
    statusText = text;
    notifyListeners();
  }

  Future<void> connect() async {
    if (!Api.instance.cfg.isReady) {
      _setState(ConnState.error, 'Alamat server / token belum diisi');
      return;
    }
    await disconnect(keepBubbles: true);
    _setState(ConnState.connecting, 'Menghubungkan…');
    try {
      final ch = Api.instance.connect();
      _ch = ch;
      _sub = ch.stream.listen(_onData, onError: _onError, onDone: _onDone, cancelOnError: false);
    } catch (e) {
      _setState(ConnState.error, 'Gagal: $e');
    }
  }

  /// Hook uji: masukkan satu event JSON dari WebSocket tanpa koneksi nyata.
  @visibleForTesting
  void debugHandle(String rawJson) => _onData(rawJson);

  void _onData(dynamic raw) {
    if (raw is! String) return;
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final type = data['type'] as String? ?? '';
    switch (type) {
      case 'ready':
        workdir = data['workdir'] as String? ?? '';
        _setState(ConnState.online, 'Terhubung');
        break;
      case 'user_ack':
        busy = true;
        steps = 0;
        turnStartedAt = DateTime.now();
        notifyListeners();
        break;
      case 'delta':
        busy = true;
        final t = data['text'] as String? ?? '';
        _endThinking();
        // kalau model sudah mengirim panel thinking, delta jawaban menyambung
        // ke bubble yang sama (seperti Claude/DeepSeek: Thinking lalu jawaban)
        final tb = bubbles.isNotEmpty && bubbles.last.kind == BubbleKind.agent
            ? bubbles.last
            : null;
        if (tb != null && tb.thinking.isNotEmpty && tb.text.isEmpty) {
          // jawaban mengalir ke bubble yang sama dengan panel thinking
          tb.text += t;
          tb.pending = false;
        } else if (bubbles.isNotEmpty &&
            bubbles.last.kind == BubbleKind.agent &&
            !bubbles.last.pending) {
          bubbles.last.text += t;
        } else {
          bubbles.add(Bubble(kind: BubbleKind.agent, text: t, ts: DateTime.now()));
        }
        notifyListeners();
        break;
      case 'thinking':
        busy = true;
        final th = data['text'] as String? ?? '';
        if (th.isEmpty) break;
        _addThinking(th);
        break;
      case 'tool_call':
        _endThinking();
        if ((data['name'] ?? '') == 'phone') {
          NotifService.instance.controlActive(
              (data['args']?['action'] ?? '').toString());
        }
        busy = true;
        _add(Bubble(
          kind: BubbleKind.tool,
          tool: data['name'] as String? ?? '',
          args: (data['args'] as Map?)?.cast<String, dynamic>() ?? {},
          risk: data['risk'] as String? ?? 'low',
          text: 'Menjalankan…',
          pending: true,
        ));
        break;
      case 'approval_request':
        _endThinking();
        NotifService.instance.approvalNeeded(
            (data['name'] ?? data['tool'] ?? '').toString());
        busy = true;
        _add(Bubble(
          kind: BubbleKind.approval,
          tool: data['tool'] as String? ?? '',
          args: (data['args'] as Map?)?.cast<String, dynamic>() ?? {},
          risk: data['risk'] as String? ?? 'medium',
          approvalId: data['approval_id'] as String? ?? '',
          text: 'Butuh izin',
          pending: true,
        ));
        break;
      case 'tool_result':
        busy = true;
        for (final b in bubbles.reversed) {
          if (b.kind == BubbleKind.tool && b.pending && b.tool == data['name']) {
            b.output = data['output'] as String? ?? '';
            b.ok = data['ok'] as bool? ?? true;
            b.pending = false;
            break;
          }
        }
        notifyListeners();
        break;
      case 'workdir':
        workdir = data['path'] as String? ?? workdir;
        notifyListeners();
        break;
      case 'done':
        _endThinking();
        busy = false;
        steps = (data['steps'] as num?)?.toInt() ?? 0;
        elapsed = (data['elapsed'] as num?)?.toDouble() ?? 0;
        final tk = (data['tokens'] as Map?)?.cast<String, dynamic>() ?? const {};
        tokensIn = (tk['in'] as num?)?.toInt() ?? 0;
        tokensOut = (tk['out'] as num?)?.toInt() ?? 0;
        // tempelkan token ke bubble tool terakhir (indikator di bawah output)
        if (tokensIn + tokensOut > 0) {
          for (final b in bubbles.reversed) {
            if (b.kind == BubbleKind.tool) {
              b.tokensIn = tokensIn;
              b.tokensOut = tokensOut;
              break;
            }
          }
        }
        lastDoneAt = DateTime.now();
        // Beri tahu pengguna bahwa jawaban siap (notifikasi lokal).
        NotifService.instance.turnDone(steps: steps, elapsed: elapsed);
        NotifService.instance.cancelControl();
        if (workdir.isEmpty) workdir = data['workdir'] as String? ?? '';
        final notice = data['notice'] as String?;
        if (notice != null) {
          _add(Bubble(kind: BubbleKind.notice, text: notice));
        }
        notifyListeners();
        break;
      case 'reset_ok':
        bubbles.clear();
        notifyListeners();
        break;
      case 'error':
        _endThinking();
        busy = false;
        _add(Bubble(kind: BubbleKind.error, text: data['message'] as String? ?? 'error'));
        break;
      case 'attachment.upload.completed':
        // Server mengonfirmasi lampiran tersimpan: tandai bubble user terkait.
        lastAttachmentEvent = data;
        final metas = (data['attachments'] as List? ?? [])
            .map((e) => Attachment.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        for (final b in bubbles.reversed) {
          if (b.kind == BubbleKind.user) {
            for (final m in metas) {
              for (final a in b.attachments) {
                if (a.id.isNotEmpty && a.id == m.id) {
                  a.status = UploadStatus.uploaded;
                  a.progress = 1;
                }
              }
            }
            break;
          }
        }
        notifyListeners();
        break;
      case 'attachment.upload.failed':
        lastAttachmentEvent = data;
        final aid = (data['attachment_id'] ?? '').toString();
        for (final b in bubbles.reversed) {
          for (final a in b.attachments) {
            if (a.id == aid) {
              a.status = UploadStatus.failed;
              a.error = (data['error'] ?? 'gagal').toString();
            }
          }
        }
        notifyListeners();
        break;
      case 'pong':
        break;
    }
  }

  void _onError(Object e) {
    _setState(ConnState.offline, 'Terputus: $e');
  }

  void _onDone() {
    if (state == ConnState.online) {
      _setState(ConnState.offline, 'Koneksi ditutup');
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 5), () {
      if (state == ConnState.offline) connect();
    });
  }

  Future<void> disconnect({bool keepBubbles = false}) async {
    _retry?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _ch?.sink.close();
    _ch = null;
    if (!keepBubbles) bubbles.clear();
    notifyListeners();
  }

  void send(String text, {List<Attachment> attachments = const []}) {
    final list = attachments.where((a) => a.bytes.isNotEmpty || a.id.isNotEmpty).toList();
    if (text.trim().isEmpty && list.isEmpty) return;
    if (_ch == null) {
      _add(Bubble(kind: BubbleKind.error, text: 'Belum tersambung ke server.'));
      return;
    }
    final bubble = Bubble(
      kind: BubbleKind.user,
      text: text.trim(),
      attachments: list,
      pending: list.isNotEmpty,
      ts: DateTime.now(),
    );
    _add(bubble);

    if (list.isEmpty) {
      _sendOverWs(bubble, text.trim(), const []);
      return;
    }
    _uploadThenSend(bubble, text.trim(), list);
  }

  /// Upload semua lampiran lebih dulu; pesan baru dikirim setelah semua
  /// dikonfirmasi server. Gagal di percobaan ini -> tombol retry di bubble.
  Future<void> _uploadThenSend(Bubble bubble, String text, List<Attachment> list) async {
    uploading = bubble;
    _cancelUpload = false;
    notifyListeners();
    for (final a in list) {
      while (!a.ready) {
        if (_cancelUpload) {
          a.status = UploadStatus.cancelled;
          break;
        }
        a.attempts++;
        a.status = UploadStatus.uploading;
        a.progress = 0;
        a.error = '';
        notifyListeners();
        try {
          final r = await Api.instance.uploadAttachment(
            fileName: a.fileName,
            mimeType: a.mimeType,
            bytes: a.bytes,
            sessionId: Api.instance.cfg.sessionId,
            source: a.source,
            onProgress: (sent, total) {
              a.progress = total <= 0 ? 0 : (sent / total).clamp(0, 1);
              notifyListeners();
            },
            isCancelled: () async => _cancelUpload,
          );
          final meta = (r['attachment'] as Map).cast<String, dynamic>();
          a.id = (meta['attachment_id'] ?? '').toString();
          a.size = (meta['file_size'] as num?)?.toInt() ?? a.bytes.length;
          a.width = (meta['width'] as num?)?.toInt() ?? 0;
          a.height = (meta['height'] as num?)?.toInt() ?? 0;
          a.hasThumb = meta['has_thumb'] == true;
          a.imageUrl = (meta['image_url'] ?? '').toString();
          a.thumbnailUrl = meta['thumbnail_url']?.toString();
          a.status = UploadStatus.uploaded;
          a.progress = 1;
        } catch (e) {
          a.status = UploadStatus.failed;
          a.error = '$e';
          if (a.attempts < 3 && !_cancelUpload) {
            await Future<void>.delayed(Duration(milliseconds: 600 * a.attempts));
            continue;
          }
        }
        notifyListeners();
        break;
      }
      if (!a.ready) break;
    }

    final ok = list.every((a) => a.ready);
    uploading = null;
    bubble.pending = false;
    notifyListeners();
    if (ok) {
      _sendOverWs(bubble, text, list);
    }
  }

  /// Ulangi upload lampiran yang gagal pada bubble user terakhir.
  Future<void> retry(Bubble bubble) async {
    if (uploading != null) return;
    bubble.pending = true;
    await _uploadThenSend(bubble, bubble.text, bubble.attachments);
  }

  /// Batalkan upload yang sedang berjalan.
  void cancelUpload() {
    _cancelUpload = true;
    notifyListeners();
  }

  void _sendOverWs(Bubble bubble, String text, List<Attachment> list) {
    try {
      _ch?.sink.add(jsonEncode({
        'type': 'message',
        'text': text,
        if (list.isNotEmpty) 'attachment_ids': list.map((a) => a.id).toList(),
        if (Api.instance.model.isNotEmpty) 'model': Api.instance.model,
      }));
    } catch (e) {
      bubble.pending = false;
      _add(Bubble(kind: BubbleKind.error, text: 'Gagal mengirim: $e'));
    }
  }

  void approve(String approvalId, bool allow, {bool always = false}) {
    _ch?.sink.add(jsonEncode({
      'type': 'approve',
      'approval_id': approvalId,
      'allow': allow,
      'always': always,
    }));
    for (final b in bubbles) {
      if (b.kind == BubbleKind.approval && b.approvalId == approvalId) {
        b.pending = false;
        b.text = allow ? 'Diizinkan' : 'Ditolak';
      }
    }
    notifyListeners();
  }

  void stop() {
    _ch?.sink.add(jsonEncode({'type': 'reset'}));
    busy = false;
    notifyListeners();
  }

  void ping() => _ch?.sink.add(jsonEncode({'type': 'ping'}));

  /// Kosongkan tampilan lalu minta backend membuang konteks sesi lama.
  Future<void> reset() async {
    bubbles.clear();
    _thinkingBubble = null;
    _thinkingStart = null;
    busy = false;
    notifyListeners();
    try {
      _ch?.sink.add(jsonEncode({'type': 'reset'}));
    } catch (_) {}
  }

  /// Tampilkan riwayat percakapan yang dibuka ulang.
  void loadHistory(List<ChatMessage> msgs) {
    bubbles.clear();
    _thinkingBubble = null;
    _thinkingStart = null;
    for (final m in msgs) {
      final atts = m.attachments
          .map((j) => Attachment.fromJson(j))
          .where((a) => a.id.isNotEmpty)
          .toList();
      if (m.content.trim().isEmpty && atts.isEmpty) continue;
      bubbles.add(Bubble(
        kind: m.isUser ? BubbleKind.user : BubbleKind.agent,
        text: m.content,
        attachments: atts,
      ));
    }
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _sub?.cancel();
    _ch?.sink.close();
    super.dispose();
  }
}
