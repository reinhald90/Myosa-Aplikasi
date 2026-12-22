import 'dart:async';
import 'dart:io';

/// Listener loopback untuk OAuth konektor (v7.9.0).
///
/// Canva (dan banyak provider MCP) hanya menerima redirect_uri loopback
/// (http://127.0.0.1:<port>/callback). Karena itu aplikasi membuka server
/// HTTP kecil di perangkat sendiri, browser diarahkan ke situ setelah
/// persetujuan, lalu `code` + `state` diteruskan ke backend.
class OAuthLoopback {
  OAuthLoopback._();
  static final OAuthLoopback instance = OAuthLoopback._();

  HttpServer? _server;
  int port = 0;

  bool get running => _server != null;

  /// Mulai listener di 127.0.0.1 (port acak). Mengembalikan redirect URI.
  Future<String> start({int preferredPort = 0}) async {
    await stop();
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4,
        preferredPort > 0 ? preferredPort : 0, shared: true);
    port = _server!.port;
    return redirectUri;
  }

  String get redirectUri => 'http://127.0.0.1:$port/callback';

  /// Tunggu satu callback (code + state) sampai `timeout`.
  Future<Map<String, String>?> waitForCode({Duration timeout = const Duration(minutes: 5)}) async {
    final srv = _server;
    if (srv == null) return null;
    final completer = Completer<Map<String, String>?>();
    late StreamSubscription<HttpRequest> sub;
    sub = srv.listen((req) async {
      final uri = req.uri;
      if (uri.path != '/callback') {
        req.response
          ..statusCode = 404
          ..write('Not found');
        await req.response.close();
        return;
      }
      final code = uri.queryParameters['code'] ?? '';
      final state = uri.queryParameters['state'] ?? '';
      final err = uri.queryParameters['error'] ?? '';
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write('<!doctype html><html><body style="background:#121214;color:#E4E4E6;'
            'font-family:sans-serif;padding:24px"><h2>Myosa: konektor terhubung</h2>'
            '<p>Kamu bisa menutup tab ini dan kembali ke aplikasi.</p></body></html>');
      await req.response.close();
      if (!completer.isCompleted) {
        completer.complete(err.isNotEmpty
            ? {'error': err}
            : {'code': code, 'state': state});
      }
      await sub.cancel();
    });
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      await sub.cancel();
      return null;
    }
  }

  Future<void> stop() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    port = 0;
  }
}
