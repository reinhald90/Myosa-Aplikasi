import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'pigeon/native_api.g.dart';

/// Hasil satu operasi native.
class NativeResult {
  const NativeResult({
    required this.ok,
    this.output = '',
    this.stderr = '',
    this.exit = -1,
    this.error,
    this.data = const {},
  });

  final bool ok;
  final String output;
  final String stderr;
  final int exit;
  final String? error;

  /// Data terstruktur lengkap dari Kotlin (info perangkat, sensor, dll).
  final Map<String, dynamic> data;

  static NativeResult failure(String msg) =>
      NativeResult(ok: false, error: msg);

  factory NativeResult.fromJson(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return NativeResult(
        ok: m['ok'] == true,
        output: (m['stdout'] ?? m['result'] ?? '').toString(),
        stderr: (m['stderr'] ?? '').toString(),
        exit: (m['exit'] as num?)?.toInt() ?? (m['ok'] == true ? 0 : -1),
        error: m['error']?.toString(),
        data: m,
      );
    } catch (e) {
      return NativeResult.failure('jawaban platform tidak valid: $e');
    }
  }

  String get summary {
    if (!ok) return 'GAGAL: ${error ?? 'exit $exit'}';
    final body = output.trim();
    return body.isEmpty ? 'OK' : body;
  }
}

/// Jembatan Dart -> MyosaAndroidBridge.kt (MethodChannel `myosa/native`).
///
/// Ini jalur utama kendali HP: tidak butuh Termux maupun root.
class MyosaAndroidBridge {
  MyosaAndroidBridge._();
  static final MyosaAndroidBridge instance = MyosaAndroidBridge._();

  static const _ch = MethodChannel('myosa/native');
  static const _devCh = MethodChannel('myosa/device');
  static const _networkCh = EventChannel('myosa/native/network');
  static const _sensorCh = EventChannel('myosa/native/sensors');

  Stream<Map<String, dynamic>>? _network;
  Stream<Map<String, dynamic>>? _sensors;

  /// Status jaringan langsung (EventChannel, dari ConnectivityManager).
  Stream<Map<String, dynamic>> get networkStream => _network ??= _networkCh
      .receiveBroadcastStream()
      .map((e) => jsonDecode(e.toString()) as Map<String, dynamic>);

  /// Nilai sensor langsung (EventChannel, dari SensorManager).
  Stream<Map<String, dynamic>> get sensorStream => _sensors ??= _sensorCh
      .receiveBroadcastStream()
      .map((e) => jsonDecode(e.toString()) as Map<String, dynamic>);

  /// v7.3.0: coba lewat Pigeon (type-safe) dulu, lalu jatuh ke MethodChannel lama.
  static final NativeApi _pigeon = NativeApi();

  /// v8.4.0: panggilan ke channel `myosa/device` (bukan `myosa/native`).
  /// Dipakai share sheet Android (`share`) dan TTS (`speak`).
  /// Mengembalikan NativeResult yang jujur: ok=true hanya bila platform
  /// benar-benar membuka dialog / mulai bicara.
  Future<NativeResult> deviceCall(String method,
      [Map<String, dynamic> args = const {}]) async {
    try {
      // _ch = 'myosa/native' untuk _call(); channel perangkat = 'myosa/device'.
      final raw = await _devCh.invokeMethod<dynamic>(method, args);
      if (raw == null) return NativeResult.failure('tidak ada jawaban platform');
      if (raw is bool) {
        return raw
            ? const NativeResult(ok: true, output: 'ok')
            : NativeResult.failure('platform menolak permintaan');
      }
      if (raw is String) return NativeResult.fromJson(raw);
      if (raw is Map) {
        return NativeResult.fromJson(jsonEncode(raw));
      }
      return NativeResult.failure('jawaban platform tidak dikenal: ${raw.runtimeType}');
    } on MissingPluginException {
      final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      return NativeResult.failure(isAndroid
          ? 'jembatan Android belum terdaftar (method=$method) — pasang APK terbaru lalu buka ulang'
          : 'jembatan Android tidak tersedia (bukan Android)');
    } catch (e) {
      return NativeResult.failure('$e');
    }
  }

  Future<NativeResult> _call(String op, [Map<String, dynamic> args = const {}]) async {
    // 1) Pigeon (channel dev.flutter.pigeon.myosa_app.NativeApi.call)
    try {
      final reply = await _pigeon.call(NativeCall(op: op, argsJson: jsonEncode(args)));
      final r = NativeResult.fromJson(reply.json);
      if (r.ok || (r.error ?? "").isNotEmpty) return r;
    } catch (_) {
      // Pigeon belum ada di APK lama -> coba MethodChannel
    }
    try {
      final raw = await _ch.invokeMethod<String>('native', {'op': op, 'args': args});
      if (raw == null) return NativeResult.failure('tidak ada jawaban platform');
      return NativeResult.fromJson(raw);
    } on MissingPluginException {
      // Bedakan "bukan Android" vs "jembatan belum terdaftar" (v7.0.0).
      final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
      return NativeResult.failure(isAndroid
          ? 'method native tidak ditemukan (op=$op, channel=myosa/native, method=native) — '
              'pastikan APK terbaru terpasang dan aplikasi dibuka ulang'
          : 'jembatan native tidak tersedia (bukan Android)');
    } catch (e) {
      return NativeResult.failure('$e');
    }
  }

  // ------------------------------------------------------------ info

  Future<NativeResult> bridgeHealth() => _call('bridge_health');

  Future<NativeResult> info() => _call('info');
  Future<NativeResult> battery() => _call('battery');
  Future<NativeResult> storage() => _call('storage');
  Future<NativeResult> network() => _call('network');
  Future<NativeResult> permissions() => _call('permissions');
  Future<NativeResult> sensors() => _call('sensors');
  Future<NativeResult> readSensor(String type, {int timeoutMs = 2000}) =>
      _call('sensor', {'type': type, 'timeout_ms': timeoutMs});
  Future<NativeResult> cameraInfo() => _call('camera_info');

  // ------------------------------------------------------------ aksi

  Future<NativeResult> camera() => _call('camera');
  Future<NativeResult> location() => _call('location');
  Future<NativeResult> contacts({int limit = 20}) => _call('contacts', {'limit': limit});
  Future<NativeResult> sms({int limit = 10}) => _call('sms', {'limit': limit});
  Future<NativeResult> toast(String text) => _call('toast', {'text': text});
  Future<NativeResult> vibrate({int ms = 400}) => _call('vibrate', {'ms': ms});
  Future<NativeResult> notification(String title, String text) =>
      _call('notification', {'title': title, 'text': text});
  Future<NativeResult> clipboardGet() => _call('clipboard_get');
  Future<NativeResult> clipboardSet(String text) => _call('clipboard_set', {'text': text});
  Future<NativeResult> tts(String text) => _call('tts', {'text': text});
  Future<NativeResult> openUrl(String url) => _call('open_url', {'url': url});
  Future<NativeResult> dial(String number) => _call('dial', {'number': number});
  /// Bagikan teks: coba channel `myosa/device` (share sheet), lalu `native:share`.
  Future<NativeResult> share(String text) async {
    final a = await deviceCall('share', {'text': text});
    if (a.ok) return a;
    final b = await _call('share', {'text': text});
    if (b.ok) return b;
    return NativeResult.failure(
        b.error ?? a.error ?? 'share sheet tidak bisa dibuka');
  }

  // ------------------------------------------------------------ automasi aplikasi (v6.0.0)

  Future<NativeResult> appList({String query = '', int limit = 100}) =>
      _call('app_list', {'query': query, 'limit': limit});
  Future<NativeResult> appInfo(String package) =>
      _call('app_info', {'package': package});
  Future<NativeResult> appOpen(String package) =>
      _call('app_open', {'package': package});
  Future<NativeResult> appActivity(String package, String activity) =>
      _call('app_activity', {'package': package, 'activity': activity});
  Future<NativeResult> appDeepLink(String url, {String package = ''}) =>
      _call('app_deeplink', {'url': url, 'package': package});
  Future<NativeResult> appShareFiles(List<String> paths,
          {String mime = '*/*', String text = ''}) =>
      _call('app_share_files', {'paths': paths, 'mime': mime, 'text': text});
  Future<NativeResult> automationStatus() => _call('app_automation_status');
  Future<NativeResult> appSettings(String package) =>
      _call('app_settings', {'package': package});

  // ------------------------------------------------------------ file (SAF)

  Future<NativeResult> safPick() => _call('saf_pick');
  Future<NativeResult> safImport() => _call('saf_import');
  Future<NativeResult> cacheStats() => _call('cache_stats');
  Future<NativeResult> cacheClean({String which = 'all'}) =>
      _call('cache_clean', {'which': which});
  Future<NativeResult> backgroundStart() => _call('backgroundStart');
  Future<NativeResult> backgroundStop() => _call('backgroundStop');
  Future<NativeResult> backgroundStatus() => _call('backgroundStatus');
  Future<NativeResult> backgroundHistory() => _call('backgroundHistory');
  Future<NativeResult> filePick({String mime = ''}) => _call('file_pick', {'mime': mime});
  Future<NativeResult> safList() => _call('saf_list');
  Future<NativeResult> safRead(String docId) => _call('saf_read', {'doc_id': docId});
  Future<NativeResult> safWrite(String name, String content) =>
      _call('saf_write', {'name': name, 'content': content});
  Future<NativeResult> appFiles() => _call('app_files');

  // ------------------------------------------------------------ screenshot

  /// Minta persetujuan Android lalu aktifkan screen capture.
  /// false = user menolak dialog (bukan error).
  Future<NativeResult> screenshotStart() => _call('screenshot_start');

  /// Ambil satu frame layar (butuh screenshotStart yang disetujui).
  Future<NativeResult> screenshotCapture({int timeoutMs = 6000}) =>
      _call('screenshot_capture', {'timeout_ms': timeoutMs});

  Future<NativeResult> screenshotStop() => _call('screenshot_stop');

  Future<NativeResult> screenshotStatus() => _call('screenshot_status');

  // ------------------------------------------------------------ terminal

  Future<NativeResult> shell(String command, {int timeoutMs = 30000}) =>
      _call('shell', {'command': command, 'timeout_ms': timeoutMs});
  Future<NativeResult> shellCancel(int id) => _call('shell_cancel', {'id': id});
  Future<NativeResult> shellCwd() => _call('shell_cwd');
  Future<NativeResult> shellCd(String path) => _call('shell_cd', {'path': path});
  Future<NativeResult> shellHistory() => _call('shell_history');

  // ------------------------------------------------------------ izin

  /// Minta izin runtime Android. true = diberikan.
  Future<bool> requestPermission(String permission) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>(
          'requestAndroidPermission', {'permission': permission});
      return r?['granted'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Status nyata tiap fitur native: granted / not_granted / unsupported /
  /// permission_required / temporarily_unavailable. Bukan tebakan UI.
  Future<Map<String, dynamic>> featureStatus() async {
    try {
      final raw = await _ch.invokeMethod<String>('featureStatus');
      if (raw == null) return {};
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Jalankan satu operasi `native:*` dari backend dengan args mentah.
  Future<Map<String, dynamic>> runAction(String op, Map<String, dynamic> args) async {
    final r = await _call(op, args);
    return {
      'ok': r.ok,
      'result': r.ok ? _describe(r) : null,
      'error': r.ok ? null : (r.error ?? 'aksi gagal'),
      'exit': r.exit,
    };
  }

  /// Ringkasan teks untuk agent dari data terstruktur.
  String _describe(NativeResult r) {
    final d = Map<String, dynamic>.from(r.data)..remove('ok');
    if (r.output.isNotEmpty) return r.output;
    return const JsonEncoder.withIndent(' ').convert(d);
  }
}
