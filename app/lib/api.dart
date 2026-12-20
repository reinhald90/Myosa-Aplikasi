import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Pengaturan koneksi yang disimpan di perangkat.
class ServerConfig {
  String baseUrl; // diisi user di tab Server, contoh: http://192.168.1.10:8787
  String token;
  String sessionId;

  ServerConfig({
    this.baseUrl = '',
    this.token = '',
    this.sessionId = 'default',
  });

  bool get isReady => baseUrl.trim().isNotEmpty && token.trim().isNotEmpty;

  String get wsUrl {
    var b = baseUrl.trim();
    if (b.startsWith('https://')) b = 'wss://${b.substring(8)}';
    if (b.startsWith('http://')) b = 'ws://${b.substring(7)}';
    b = b.replaceAll(RegExp(r'/+$'), '');
    return '$b/ws/chat?token=${Uri.encodeQueryComponent(token)}'
        '&session_id=${Uri.encodeQueryComponent(sessionId)}';
  }

  String get httpBase => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get headers => {'X-Token': token, 'Content-Type': 'application/json'};
}

/// Penyimpanan pengaturan + klien REST.
class Api {
  Api._();
  static final Api instance = Api._();

  static const _kUrl = 'myosa.baseUrl';
  static const _kToken = 'myosa.token';
  static const _kSession = 'myosa.session';
  static const _kModel = 'myosa.model';
  static const _kProviderName = 'myosa.providerName';
  static const _kBaseApi = 'myosa.providerBase';

  final ServerConfig cfg = ServerConfig();
  String model = '';
  String providerName = '';
  String providerBase = '';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    cfg.baseUrl = p.getString(_kUrl) ?? '';
    cfg.token = p.getString(_kToken) ?? '';
    cfg.sessionId = p.getString(_kSession) ?? 'default';
    model = p.getString(_kModel) ?? '';
    providerName = p.getString(_kProviderName) ?? '';
    providerBase = p.getString(_kBaseApi) ?? '';
    // Default: VPS yang sudah ada di proyek. Bisa diganti di halaman VPS.
    if (cfg.baseUrl.trim().isEmpty) {
      cfg.baseUrl = defaultBaseUrl;
    }
  }

  /// Backend utama (VPS) bawaan proyek. Token tidak pernah ditanam di kode.
  static const defaultBaseUrl = 'https://167.71.223.167.nip.io';

  Future<void> saveConnection({String? baseUrl, String? token, String? sessionId}) async {
    final p = await SharedPreferences.getInstance();
    if (baseUrl != null) {
      cfg.baseUrl = baseUrl.trim();
      await p.setString(_kUrl, cfg.baseUrl);
    }
    if (token != null) {
      cfg.token = token.trim();
      await p.setString(_kToken, cfg.token);
    }
    if (sessionId != null) {
      cfg.sessionId = sessionId.trim();
      await p.setString(_kSession, cfg.sessionId);
    }
  }

  Future<void> saveModel(String m) async {
    model = m;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kModel, m);
  }

  Future<void> saveProviderLabel(String name, String base) async {
    providerName = name;
    providerBase = base;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kProviderName, name);
    await p.setString(_kBaseApi, base);
  }

  Uri _u(String path, [Map<String, String>? q]) {
    final uri = Uri.parse('${cfg.httpBase}$path');
    return q == null ? uri : uri.replace(queryParameters: {...uri.queryParameters, ...q});
  }

  Future<Map<String, dynamic>> get(String path, [Map<String, String>? q]) async {
    final r = await http
        .get(_u(path, q), headers: cfg.headers)
        .timeout(const Duration(seconds: 25));
    return _decode(r);
  }

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body, [Map<String, String>? q]) async {
    final r = await http
        .post(_u(path, q), headers: cfg.headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 60));
    return _decode(r);
  }

  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) async {
    final r = await http
        .put(_u(path), headers: cfg.headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 30));
    return _decode(r);
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final r = await http.delete(_u(path), headers: cfg.headers).timeout(const Duration(seconds: 20));
    return _decode(r);
  }

  Future<Map<String, dynamic>> patch(String path, [Map<String, dynamic>? body]) async {
    final r = await http
        .patch(_u(path), headers: cfg.headers, body: jsonEncode(body ?? {}))
        .timeout(const Duration(seconds: 20));
    return _decode(r);
  }

  Future<Map<String, dynamic>> upload(String path, String filename, List<int> bytes, {String folder = '.'}) async {
    final req = http.MultipartRequest('POST', _u('/api/files/upload', {'path': folder}))
      ..headers['X-Token'] = cfg.token
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final res = await req.send().timeout(const Duration(minutes: 3));
    final text = await res.stream.bytesToString();
    if (res.statusCode >= 400) throw ApiException(_errMsg(text, res.statusCode));
    return jsonDecode(text) as Map<String, dynamic>;
  }

  /// Unggah lampiran chat (gambar/dokumen) ke attachment store backend.
  ///
  /// Memakai streamed request supaya progres kirim nyata bisa dilaporkan,
  /// dan tidak pernah dianggap sukses sebelum server mengonfirmasi 200
  /// dengan attachment_id. Lempar ApiException bila gagal.
  Future<Map<String, dynamic>> uploadAttachment({
    required String fileName,
    required String mimeType,
    required List<int> bytes,
    String sessionId = '',
    String source = 'upload',
    void Function(double sent, double total)? onProgress,
    Future<bool> Function()? isCancelled,
  }) async {
    final boundary = 'myosa${DateTime.now().microsecondsSinceEpoch}';
    final head = utf8.encode('--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$fileName"\r\n'
        'Content-Type: $mimeType\r\n\r\n');
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    final total = head.length + bytes.length + tail.length;

    final req = http.StreamedRequest(
      'POST',
      _u('/api/attachments', {
        if (sessionId.isNotEmpty) 'session_id': sessionId,
        'source': source,
      }),
    )
      ..headers['X-Token'] = cfg.token
      ..headers['Content-Type'] = 'multipart/form-data; boundary=$boundary'
      ..contentLength = total;

    var sent = 0;
    void emit(int n) {
      sent += n;
      onProgress?.call(sent.toDouble(), total.toDouble());
    }

    const chunk = 32 * 1024;
    var i = 0;
    final parts = <List<int>>[head, bytes, tail];
    for (final part in parts) {
      while (i < part.length) {
        if (isCancelled != null && await isCancelled()) {
          throw ApiException('dibatalkan');
        }
        final end = (i + chunk < part.length) ? i + chunk : part.length;
        final slice = part.sublist(i, end);
        req.sink.add(slice);
        emit(slice.length);
        i = end;
        await Future<void>.delayed(Duration.zero); // beri kesempatan UI update
      }
      i = 0;
    }
    req.sink.close();

    final streamed = await req.send().timeout(const Duration(minutes: 3));
    final text = await streamed.stream.bytesToString();
    if (streamed.statusCode >= 400) throw ApiException(_errMsg(text, streamed.statusCode));
    final data = jsonDecode(text) as Map<String, dynamic>;
    if (data['attachment'] == null) {
      throw ApiException('server tidak mengonfirmasi lampiran');
    }
    return data;
  }

  /// URL gambar lampiran yang bisa dimuat Image.network (token disertakan).
  String attachmentUrl(String pathOrUrl) {
    final p = pathOrUrl.startsWith('http') ? Uri.parse(pathOrUrl).path : pathOrUrl;
    final sep = p.contains('?') ? '&' : '?';
    return '${cfg.httpBase}$p${sep}token=${Uri.encodeQueryComponent(cfg.token)}';
  }

  /// Header untuk Image.network yang membutuhkan otorisasi.
  Map<String, String> get imageHeaders => {'X-Token': cfg.token};

  String downloadUrl(String path) {
    final q = Uri.encodeQueryComponent(path);
    final t = Uri.encodeQueryComponent(cfg.token);
    return '${cfg.httpBase}/api/files/download?path=$q&token=$t';
  }

  Map<String, dynamic> _decode(http.Response r) {
    final text = utf8.decode(r.bodyBytes);
    if (r.statusCode >= 400) throw ApiException(_errMsg(text, r.statusCode));
    if (text.trim().isEmpty) return {};
    final data = jsonDecode(text);
    return data is Map<String, dynamic> ? data : {'data': data};
  }

  String _errMsg(String body, int code) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] != null) return j['error'].toString();
      if (j is Map && j['detail'] != null) return j['detail'].toString();
    } catch (_) {}
    return 'HTTP $code';
  }

  /// Buka kanal WebSocket chat.
  WebSocketChannel connect() => WebSocketChannel.connect(Uri.parse(cfg.wsUrl));
}

class ApiException implements Exception {
  ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}
