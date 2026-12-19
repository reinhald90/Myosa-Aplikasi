import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// Menyambungkan HP ke backend (`/ws/device`) dan menjalankan aksi yang diminta.
///
/// Keamanan: perintah dari server hanya berjalan kalau layanan aksesibilitas
/// aktif dan user sudah menyetujuinya lewat kartu izin di layar chat.
class DeviceService extends ChangeNotifier {
  static const _channel = MethodChannel('myosa/device');

  bool connected = false;
  bool a11yEnabled = false;
  bool a11yRunning = false;
  bool notifEnabled = false;
  bool notifRunning = false;
  String model = '';
  int androidSdk = 0;
  String statusText = 'Belum tersambung';
  final List<String> log = [];

  WebSocketChannel? _ws;
  StreamSubscription? _sub;
  Timer? _retry;
  Timer? _ping;

  bool get canControl => a11yRunning;

  Future<void> refreshStatus() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('status');
      if (r == null) return;
      a11yEnabled = r['enabled'] == true;
      a11yRunning = r['running'] == true;
      notifEnabled = r['notifEnabled'] == true;
      notifRunning = r['notifRunning'] == true;
      model = (r['model'] ?? '').toString();
      androidSdk = (r['android'] as num?)?.toInt() ?? 0;
      notifyListeners();
    } catch (_) {
      // platform selain Android: biarkan nilai apa adanya
    }
  }

  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod('openSettings');
    } catch (e) {
      _addLog('gagal buka pengaturan: $e');
    }
  }

  Future<void> openNotificationSettings() async {
    try {
      await _channel.invokeMethod('openNotificationSettings');
    } catch (e) {
      _addLog('gagal buka pengaturan notifikasi: $e');
    }
  }

  void connect() {
    if (!Api.instance.cfg.isReady) {
      statusText = 'Alamat server / token belum diisi';
      notifyListeners();
      return;
    }
    _retry?.cancel();
    _teardown();
    statusText = 'Menyambungkan…';
    notifyListeners();
    try {
      final base = Api.instance.cfg.httpBase
          .replaceFirst('https://', 'wss://')
          .replaceFirst('http://', 'ws://');
      final uri = Uri.parse('$base/ws/device'
          '?token=${Uri.encodeQueryComponent(Api.instance.cfg.token)}');
      final ws = WebSocketChannel.connect(uri);
      _ws = ws;
      _sub = ws.stream.listen(_onData, onError: _onError, onDone: _onDone, cancelOnError: false);
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 25), (_) {
        _ws?.sink.add(jsonEncode({'type': 'ping'}));
      });
      _sendInfo();
    } catch (e) {
      statusText = 'Gagal: $e';
      notifyListeners();
      _scheduleRetry();
    }
  }

  void _sendInfo() {
    _ws?.sink.add(jsonEncode({
      'type': 'info',
      'info': {
        'model': model,
        'android': androidSdk,
        'accessibility': a11yRunning,
      },
    }));
  }

  Future<void> _onData(dynamic raw) async {
    if (raw is! String) return;
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (data['type']) {
      case 'hello':
        connected = true;
        statusText = 'HP tersambung ke backend';
        _addLog('tersambung ke backend');
        notifyListeners();
        break;
      case 'pong':
        connected = true;
        notifyListeners();
        break;
      case 'cmd':
        await _handleCommand(data);
        break;
    }
  }

  Future<void> _handleCommand(Map<String, dynamic> data) async {
    final id = (data['id'] ?? '').toString();
    final action = (data['action'] ?? '').toString();
    final args = (data['args'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};

    await refreshStatus();
    String label = action;
    if (args['text'] != null) label = '$action "${args['text']}"';
    if (args['x'] != null) label = '$action (${args['x']},${args['y']})';
    _addLog('perintah: $label');

    Map<String, dynamic> res;
    try {
      if (action == 'open_app') {
        final r = await _channel.invokeMapMethod<String, dynamic>('openApp',
            {'package': args['package'] ?? ''});
        res = r ?? {'ok': false, 'error': 'tidak ada jawaban platform'};
      } else {
        final r = await _channel.invokeMapMethod<String, dynamic>('run',
            {'action': action, 'args': args});
        res = r ?? {'ok': false, 'error': 'tidak ada jawaban platform'};
      }
    } catch (e) {
      res = {'ok': false, 'error': '$e'};
    }

    _addLog('hasil: ${res['ok'] == true ? 'ok' : res['error']}');
    _ws?.sink.add(jsonEncode({
      'type': 'result',
      'id': id,
      'ok': res['ok'] == true,
      'result': res['result'],
      'error': res['error'],
    }));
  }

  void _onError(Object e) {
    connected = false;
    statusText = 'Terputus: $e';
    notifyListeners();
    _scheduleRetry();
  }

  void _onDone() {
    connected = false;
    statusText = 'Koneksi HP ditutup';
    notifyListeners();
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 6), connect);
  }

  void _teardown() {
    _ping?.cancel();
    _ping = null;
    _sub?.cancel();
    _sub = null;
    _ws?.sink.close();
    _ws = null;
  }

  void disconnect() {
    _retry?.cancel();
    _teardown();
    connected = false;
    statusText = 'Terputus manual';
    notifyListeners();
  }

  void _addLog(String line) {
    final t = DateTime.now();
    final stamp = '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
    log.insert(0, '[$stamp] $line');
    if (log.length > 80) log.removeLast();
    notifyListeners();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _teardown();
    super.dispose();
  }
}
