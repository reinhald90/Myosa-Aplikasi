import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'history_models.dart';
import 'models.dart';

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

  WebSocketChannel? _ch;
  StreamSubscription? _sub;
  Timer? _retry;

  void _add(Bubble b) {
    bubbles.add(b);
    notifyListeners();
  }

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
        notifyListeners();
        break;
      case 'delta':
        busy = true;
        final t = data['text'] as String? ?? '';
        if (bubbles.isNotEmpty && bubbles.last.kind == BubbleKind.agent && !bubbles.last.pending) {
          bubbles.last.text += t;
        } else {
          bubbles.add(Bubble(kind: BubbleKind.agent, text: t));
        }
        notifyListeners();
        break;
      case 'thinking':
        break;
      case 'tool_call':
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
        busy = false;
        steps = (data['steps'] as num?)?.toInt() ?? 0;
        elapsed = (data['elapsed'] as num?)?.toDouble() ?? 0;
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
        busy = false;
        _add(Bubble(kind: BubbleKind.error, text: data['message'] as String? ?? 'error'));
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

  void send(String text) {
    if (text.trim().isEmpty) return;
    if (_ch == null) {
      _add(Bubble(kind: BubbleKind.error, text: 'Belum tersambung ke server.'));
      return;
    }
    _add(Bubble(kind: BubbleKind.user, text: text.trim()));
    _ch!.sink.add(jsonEncode({
      'type': 'message',
      'text': text.trim(),
      if (Api.instance.model.isNotEmpty) 'model': Api.instance.model,
    }));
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
    busy = false;
    notifyListeners();
    try {
      _ch?.sink.add(jsonEncode({'type': 'reset'}));
    } catch (_) {}
  }

  /// Tampilkan riwayat percakapan yang dibuka ulang.
  void loadHistory(List<ChatMessage> msgs) {
    bubbles.clear();
    for (final m in msgs) {
      if (m.content.trim().isEmpty) continue;
      bubbles.add(Bubble(
        kind: m.isUser ? BubbleKind.user : BubbleKind.agent,
        text: m.content,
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
