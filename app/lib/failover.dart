import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'termux_api.dart';

/// Status satu backend (primer atau sekunder).
class BackendHealth {
  const BackendHealth({
    required this.name,
    required this.url,
    required this.ok,
    this.detail = '',
    this.ms = 0,
  });

  final String name;
  final String url;
  final bool ok;
  final String detail;
  final int ms;

  Map<String, dynamic> toJson() =>
      {'name': name, 'url': url, 'ok': ok, 'detail': detail, 'ms': ms};
}

/// Pemilih backend otomatis: primer dulu, failover ke sekunder kalau primer
/// gagal melewati ambang, lalu kembali lagi saat primer pulih.
///
/// Prinsip:
///  * Hanya SATU backend dipakai untuk pekerjaan pada satu waktu.
///  * Failover tidak dilakukan saat agent sedang bekerja (busy), supaya sesi
///    dan pekerjaan berjalan tidak hilang.
///  * Sekunder dianggap tersedia hanya kalau /health benar-benar menjawab.
class FailoverManager extends ChangeNotifier {
  static final FailoverManager instance = FailoverManager._();
  FailoverManager._();

  static const _kPrimary = 'myosa.primaryUrl';
  static const _kSecondary = 'myosa.secondaryUrl';
  static const _kAuto = 'myosa.autoFailover';

  /// Ambang: 2 kegagalan berturut-turut sebelum failover.
  static const failThreshold = 2;

  String primaryUrl = '';
  String secondaryUrl = '';
  bool autoFailover = true;

  bool usingSecondary = false;
  int failures = 0;
  int checks = 0;
  BackendHealth? lastPrimary;
  BackendHealth? lastSecondary;
  String lastEvent = 'belum ada pemeriksaan';
  Timer? _timer;

  /// Dipanggil sebelum pindah backend. Mengembalikan false = jangan pindah.
  Future<bool> Function()? canSwitch;

  bool get configured => secondaryUrl.trim().isNotEmpty;

  /// Diisi oleh shell: memberi tahu apakah agent sedang bekerja.
  bool busy = false;

  /// Dipanggil setelah backend aktif berganti, supaya klien menyambung ulang
  /// ke backend baru (WS chat + kanal HP).
  Future<void> Function()? onSwitched;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    primaryUrl = p.getString(_kPrimary) ?? '';
    secondaryUrl = p.getString(_kSecondary) ?? '';
    autoFailover = p.getBool(_kAuto) ?? true;
    notifyListeners();
  }

  Future<void> save({String? primary, String? secondary, bool? auto}) async {
    final p = await SharedPreferences.getInstance();
    if (primary != null) {
      primaryUrl = primary.trim();
      await p.setString(_kPrimary, primaryUrl);
    }
    if (secondary != null) {
      secondaryUrl = secondary.trim();
      await p.setString(_kSecondary, secondaryUrl);
    }
    if (auto != null) {
      autoFailover = auto;
      await p.setBool(_kAuto, autoFailover);
    }
    notifyListeners();
  }

  // ------------------------------------------------------------- health check

  Future<BackendHealth> check(String name, String url) async {
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) {
      return BackendHealth(name: name, url: '', ok: false, detail: 'URL kosong');
    }
    final t0 = DateTime.now();
    try {
      final r = await http
          .get(Uri.parse('$clean/health'))
          .timeout(const Duration(seconds: 6));
      final ms = DateTime.now().difference(t0).inMilliseconds;
      if (r.statusCode != 200) {
        return BackendHealth(name: name, url: clean, ok: false,
            detail: 'HTTP ${r.statusCode}', ms: ms);
      }
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      return BackendHealth(name: name, url: clean, ok: j['ok'] == true,
          detail: (j['app'] ?? '').toString(), ms: ms);
    } on TimeoutException {
      return BackendHealth(name: name, url: clean, ok: false, detail: 'timeout 6s');
    } catch (e) {
      return BackendHealth(name: name, url: clean, ok: false, detail: '$e');
    }
  }

  /// Satu siklus pemeriksaan + keputusan failover.
  Future<void> tick({bool force = false}) async {
    checks++;
    lastPrimary = await check('primary', primaryUrl);
    if (configured) {
      lastSecondary = await check('secondary', secondaryUrl);
    }

    if (!autoFailover && !force) {
      notifyListeners();
      return;
    }

    if (lastPrimary!.ok) {
      failures = 0;
      if (usingSecondary) {
        // kembali ke primer hanya kalau tidak ada pekerjaan berjalan
        if (await _maySwitch()) {
          await _usePrimary('backend utama pulih');
        }
      }
    } else {
      failures++;
      if (failures >= failThreshold && !usingSecondary) {
        if (lastSecondary?.ok == true) {
          if (await _maySwitch()) {
            await _useSecondary('backend utama gagal ($failures×)');
          }
        } else {
          lastEvent = configured
              ? 'backend utama gagal & sekunder tidak sehat'
              : 'backend utama gagal & sekunder belum diatur';
        }
      }
    }
    notifyListeners();
  }

  Future<bool> _maySwitch() async {
    if (busy) {
      lastEvent = 'tunda pindah: agent sedang bekerja';
      return false;
    }
    final guard = canSwitch;
    if (guard != null && !await guard()) return false;
    return true;
  }

  Future<void> _useSecondary(String reason) async {
    await Api.instance.saveConnection(baseUrl: secondaryUrl);
    usingSecondary = true;
    lastEvent = 'failover → sekunder ($reason)';
    notifyListeners();
    await _notifySwitched();
  }

  Future<void> _usePrimary(String reason) async {
    await Api.instance.saveConnection(baseUrl: primaryUrl);
    usingSecondary = false;
    lastEvent = 'kembali ke utama ($reason)';
    notifyListeners();
    await _notifySwitched();
  }

  Future<void> _notifySwitched() async {
    final cb = onSwitched;
    if (cb == null) return;
    try {
      await cb();
    } catch (e) {
      lastEvent = 'gagal menyambung ulang: $e';
      notifyListeners();
    }
  }

  /// Pindah manual (dipakai tombol di tab Server).
  Future<String> switchTo(bool secondary) async {
    if (secondary) {
      if (!configured) return 'URL sekunder belum diatur';
      final h = await check('secondary', secondaryUrl);
      lastSecondary = h;
      if (!h.ok) {
        notifyListeners();
        return 'sekunder tidak sehat: ${h.detail}';
      }
      await _useSecondary('pilihan manual');
      failures = failThreshold;
      notifyListeners();
      return 'aktif: sekunder';
    }
    await _usePrimary('pilihan manual');
    failures = 0;
    notifyListeners();
    return 'aktif: utama';
  }

  void startMonitor() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => tick());
    tick();
  }

  void stopMonitor() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    stopMonitor();
    super.dispose();
  }
}

/// Kontrol backend sekunder yang berjalan di dalam Termux (Android).
///
/// Backend sekunder = salinan backend Myosa yang dijalankan lewat Termux.
/// Dianggap tersedia hanya kalau /health menjawab di port yang dipilih.
class SecondaryBackend extends ChangeNotifier {
  static final SecondaryBackend instance = SecondaryBackend._();
  SecondaryBackend._();

  static const _kPort = 'myosa.secondaryPort';
  static const _kInstalled = 'myosa.secondaryInstalled';
  static const _kScript = 'myosa.secondaryScript';

  int port = 8788;
  bool installed = false;
  String script = '';
  DateTime? startedAt;
  String status = 'belum diperiksa';
  String log = '';
  bool busy = false;

  String get baseUrl => 'http://127.0.0.1:$port';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    port = p.getInt(_kPort) ?? 8788;
    installed = p.getBool(_kInstalled) ?? false;
    script = p.getString(_kScript) ?? '';
    notifyListeners();
  }

  Future<void> savePort(int p) async {
    port = p;
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kPort, p);
    notifyListeners();
  }

  /// Perintah termux yang dipakai manual (didokumentasikan, bukan jalan otomatis).
  String get runCommandHint =>
      'cd ~/myosa-secondary && .venv/bin/python -m uvicorn main:app --host 127.0.0.1 --port $port';

  /// Pasang backend sekunder: tulis skrip, buat venv, salin backend Myosa.
  /// Tidak menyamar: kalau langkah gagal, status gagal dan alasannya jelas.
  Future<String> installTermux() async {
    if (!TermuxApi.instance.ready) {
      return 'Termux belum siap (izin RUN_COMMAND / Termux:API).';
    }
    busy = true;
    status = 'memasang...';
    notifyListeners();

    const script = '''
set -e
mkdir -p ~/myosa-secondary
cd ~/myosa-secondary
if [ ! -d .venv ]; then python3 -m venv .venv; fi
. .venv/bin/activate
pip install --quiet --upgrade pip
pip install --quiet fastapi uvicorn httpx openai pydantic python-multipart
echo "OK_MYOSA_SECONDARY_READY"
''';
    final r = await TermuxApi.instance.run(
      'termux_bash',
      args: ['-c', script],
      allowSensitive: false,
      timeoutMs: 120000,
    );
    busy = false;
    if (r.ok && r.output.contains('OK_MYOSA_SECONDARY_READY')) {
      installed = true;
      status = 'terpasang';
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(_kInstalled, true);
      await sp.setString(_kScript, script);
      notifyListeners();
      return 'Backend sekunder terpasang di Termux';
    }
    status = 'gagal pasang: ${r.error ?? r.stderr}';
    log = r.summary;
    notifyListeners();
    return status;
  }

  /// Mulai server di Termux.
  Future<String> start() async {
    if (!TermuxApi.instance.ready) return 'Termux belum siap.';
    busy = true;
    status = 'menyalakan...';
    notifyListeners();
    final r = await TermuxApi.instance.run(
      'termux_bash',
      args: ['-c', 'pkill -f "uvicorn main:app.*--port $port" 2>/dev/null; '
          'cd ~/myosa-secondary && nohup .venv/bin/python -m uvicorn main:app '
          '--host 127.0.0.1 --port $port > server.log 2>&1 & echo STARTED'],
      timeoutMs: 30000,
    );
    busy = false;
    if (!r.ok) {
      status = 'gagal nyala: ${r.error ?? r.stderr}';
      notifyListeners();
      return status;
    }
    startedAt = DateTime.now();
    status = 'menyalakan, cek kesehatan...';
    notifyListeners();
    await Future<void>.delayed(const Duration(seconds: 3));
    final h = await FailoverManager.instance.check('secondary', baseUrl);
    FailoverManager.instance.lastSecondary = h;
    status = h.ok ? 'berjalan (${h.ms}ms)' : 'proses nyala tapi /health gagal: ${h.detail}';
    notifyListeners();
    return status;
  }

  Future<String> stop() async {
    busy = true;
    notifyListeners();
    final r = await TermuxApi.instance.run(
      'termux_bash',
      args: ['-c', 'pkill -f "uvicorn main:app.*--port $port"; echo STOPPED'],
      timeoutMs: 20000,
    );
    busy = false;
    startedAt = null;
    status = r.ok ? 'dihentikan' : 'gagal hentikan: ${r.error ?? r.stderr}';
    notifyListeners();
    return status;
  }

  Future<String> refreshLog() async {
    final r = await TermuxApi.instance.run(
      'termux_bash',
      args: ['-c', 'tail -n 40 ~/myosa-secondary/server.log 2>/dev/null || echo "(belum ada log)"'],
      timeoutMs: 15000,
    );
    log = r.summary;
    notifyListeners();
    return log;
  }

  Future<void> refreshHealth() async {
    final h = await FailoverManager.instance.check('secondary', baseUrl);
    FailoverManager.instance.lastSecondary = h;
    status = h.ok ? 'berjalan (${h.ms}ms)' : 'tidak sehat: ${h.detail}';
    notifyListeners();
  }
}
