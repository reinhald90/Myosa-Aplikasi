import 'dart:convert';

import 'package:flutter/material.dart';

import 'device_service.dart';
import 'myosa_android_bridge.dart';
import 'termux_api.dart';
import 'theme.dart';

/// Tab HP: workspace perangkat Myosa.
///
/// Semua status diambil dari sistem Android lewat MyosaAndroidBridge
/// (bukan tebakan): model, versi Android, baterai, storage, sensor,
/// kamera, izin, layanan aktif, dan operasi terakhir.
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key, required this.service});
  final DeviceService service;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  String? _busy;
  NativeResult? _last;
  Map<String, dynamic> _info = {};
  List<dynamic> _sensors = [];
  Map<String, dynamic> _cam = {};
  Map<String, dynamic> _perms = {};
  Map<String, dynamic> _net = {};
  Map<String, dynamic> _featureStatus = {};
  Map<String, dynamic> _bridge = {};
  String _bridgeError = '';
  bool _bgRunning = false;
  String _bgInfo = '';
  String _importInfo = '';
  String _cacheInfo = '';
  bool _loading = false;
  String _infoError = '';
  bool _loaded = false;

  static const _quick = [
    ('info', 'Info perangkat'),
    ('battery', 'Baterai'),
    ('storage', 'Penyimpanan'),
    ('network', 'Jaringan'),
    ('sensors', 'Sensor'),
    ('toast', 'Toast'),
    ('vibrate', 'Getar'),
    ('camera', 'Kamera'),
    ('location', 'Lokasi'),
    ('contacts', 'Kontak'),
    ('sms', 'SMS'),
  ];

  /// Operasi native yang butuh izin runtime Android, beserta penjelasan
  /// singkat. Hanya izin fitur yang dipakai yang diminta, satu per satu.
  static const _needsPermission = <String, (String, String)>{
    'camera': ('android.permission.CAMERA',
        'Kamera dipakai untuk mengambil foto lewat aplikasi ini.'),
    'location': ('android.permission.ACCESS_FINE_LOCATION',
        'Lokasi dipakai untuk membaca posisi perangkat saat kamu memintanya.'),
    'contacts': ('android.permission.READ_CONTACTS',
        'Kontak dibaca hanya saat kamu meminta daftar kontak.'),
    'sms': ('android.permission.READ_SMS',
        'SMS dibaca hanya saat kamu meminta daftar pesan masuk.'),
  };

  /// Pastikan izin ada sebelum operasi. true = boleh lanjut.
  Future<bool> _ensurePermission(String op) async {
    final need = _needsPermission[op];
    if (need == null) return true;
    final (perm, reason) = need;
    final bridge = MyosaAndroidBridge.instance;

    if (await bridge.requestPermission(perm)) return true;
    if (!mounted) return false;

    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        title: Text('Izin diperlukan: ${perm.split('.').last}',
            style: const TextStyle(fontSize: 14)),
        content: Text(
          '$reason\n\nMyosa hanya meminta izin ini saat fitur dipakai. '
          'Tanpa izin, fitur ini tidak bisa berjalan.',
          style: const TextStyle(fontSize: 12.5, color: Ag.dim, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti', style: TextStyle(color: Ag.dim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka pengaturan'),
          ),
        ],
      ),
    );
    if (open == true) await widget.service.openAppSettings();
    return false;
  }

  @override
  void initState() {
    super.initState();
    widget.service.addListener(_onChange);
    widget.service.refreshStatus();
    _load();
  }

  @override
  void dispose() {
    widget.service.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _infoError = '';
    });
    final b = MyosaAndroidBridge.instance;
    final info = await b.info();
    final sensors = await b.sensors();
    final cam = await b.cameraInfo();
    final perms = await b.permissions();
    final net = await b.network();
    final feat = await b.featureStatus();
    final br = await b.bridgeHealth();
    final bg = await b.backgroundStatus();
    final cs = await b.cacheStats();
    if (!mounted) return;
    setState(() {
      _cacheInfo = cs.ok
          ? 'cache ${cs.data['total_bytes'] ?? 0} byte · '
              '${cs.data['total_files'] ?? 0} berkas'
          : 'gagal cek cache: ${cs.error ?? '-'}';
      _bgRunning = bg.ok && bg.data['running'] == true;
      _bgInfo = bg.ok ? 'berjalan ${bg.data['uptime_s'] ?? 0}s · ${bg.data['history_count'] ?? 0} catatan' : '';
      _bridge = br.ok ? br.data : {};
      if (br.ok) {
        _bridgeError = '';
      } else {
        // Sertakan op yang gagal + petunjuk, bukan pesan umum (v7.2.1).
        final raw = br.error ?? 'tidak ada jawaban';
        _bridgeError = 'Kesehatan jembatan gagal (op=bridge_health): $raw\n'
            'Periksa: APK terbaru terpasang, aplikasi dibuka ulang, '
            'dan panel ini diambil dari layar HP (bukan web).';
      }
      _loading = false;
      _loaded = info.ok && info.data.isNotEmpty;
      if (!info.ok) _infoError = info.error ?? 'data perangkat tidak terbaca';
      _info = info.ok ? info.data : {};
      _sensors = sensors.ok ? ((sensors.data['sensors'] as List?) ?? []) : [];
      _cam = cam.ok ? cam.data : {};
      _perms = perms.ok ? perms.data : {};
      _net = net.ok ? net.data : {};
      _featureStatus = feat;
    });
  }

  /// Nilai + alasan bila kosong (bukan "-" tanpa penjelasan).
  String _val(dynamic v, String fallback) {
    final t = (v ?? '').toString().trim();
    if (t.isEmpty || t == '-') return fallback;
    return t;
  }

  Future<void> _cekCache() async {
    final r = await MyosaAndroidBridge.instance.cacheStats();
    if (!mounted) return;
    setState(() {
      _cacheInfo = r.ok
          ? 'cache ${r.data['total_bytes'] ?? 0} byte · '
              '${r.data['total_files'] ?? 0} berkas · '
              '${(r.data['parts'] as List? ?? []).map((e) {
                final m = e as Map;
                final note = (m['note'] ?? '').toString();
                return note.isEmpty
                    ? '${m['name']}=${m['bytes']}'
                    : '${m['name']}=${m['bytes']} ($note)';
              }).join(' · ')}'
          : 'gagal cek cache: ${r.error ?? '-'}';
    });
  }

  Future<void> _bersihkanCache() async {
    setState(() => _busy = 'cache');
    final r = await MyosaAndroidBridge.instance.cacheClean();
    if (!mounted) return;
    setState(() {
      _busy = null;
      _cacheInfo = r.ok
          ? 'dibersihkan: ${r.data['freed_files'] ?? 0} berkas, '
              '${r.data['freed_bytes'] ?? 0} byte'
          : 'gagal bersihkan: ${r.error ?? '-'}';
    });
  }

  Future<void> _toggleBackground() async {
    final b = MyosaAndroidBridge.instance;
    setState(() => _busy = 'background');
    final r = _bgRunning ? await b.backgroundStop() : await b.backgroundStart();
    if (!mounted) return;
    setState(() {
      _busy = null;
      _bgRunning = r.ok && !_bgRunning;
    });
    await _load();
    if (mounted && !r.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: ${r.error ?? 'tidak diketahui'}')));
    }
  }

  /// Pilih folder lewat SAF (dialog Android) lalu salin semua berkasnya ke
  /// workspace aplikasi. Hasil nyata: jumlah berkas + total byte.
  Future<void> _pilihDanAmbilFile() async {
    final b = MyosaAndroidBridge.instance;
    setState(() {
      _busy = 'saf';
      _importInfo = 'Menunggu pilihan folder…';
    });
    final pick = await b.safPick();
    if (!mounted) return;
    if (!pick.ok) {
      setState(() {
        _busy = null;
        _importInfo = 'Batal / gagal memilih folder: ${pick.error ?? '-'}';
      });
      return;
    }
    final imp = await b.safImport();
    if (!mounted) return;
    setState(() {
      _busy = null;
      _importInfo = imp.ok
          ? 'Diambil ${imp.data['count'] ?? 0} berkas · '
              '${imp.data['total_bytes'] ?? 0} byte → ${imp.data['dir'] ?? ''}'
          : 'Gagal: ${imp.error ?? 'tidak diketahui'}';
    });
  }

  Future<void> _run(String op) async {
    if (!await _ensurePermission(op)) return;
    if (!mounted) return;
    setState(() => _busy = op);
    final r = await widget.service.runNative(op);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _last = r;
    });
    if (op == 'info' || op == 'sensors') _load();
    // Hasil nyata dari Android: status izin bisa berubah setelah dialog.
    final feat = await MyosaAndroidBridge.instance.featureStatus();
    if (mounted && feat.isNotEmpty) setState(() => _featureStatus = feat);
  }

  static String _bytes(num b) {
    if (b <= 0) return '-';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = b.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[i]}';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.service;
    final info = _info;
    final bat = (info['battery'] as Map?) ?? {};
    final sto = (info['storage'] as Map?) ?? {};
    final a11yOk = s.a11yRunning;

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
      children: [
        // ------------------------------------------------ identitas perangkat
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.smartphone, size: 16, color: Ag.violet),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Perangkat Android',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                  Tag(
                      _loading
                          ? 'MEMUAT'
                          : (_loaded ? 'SIAP' : 'BELUM TERBACA'),
                      color: _loading
                          ? Ag.clay
                          : (_loaded ? Ag.sage : Ag.danger)),
                ],
              ),
              if (_infoError.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Info perangkat belum terbaca: $_infoError',
                      style: const TextStyle(fontSize: 11.5, color: Ag.danger)),
                ),
              const SizedBox(height: 10),
              StatRow('Model', _val('${info['manufacturer'] ?? ''} ${info['model'] ?? ''}'.trim(),
                  'belum terbaca — tekan "Muat ulang info"')),
              StatRow('Android',
                  "${_val(info['android_version'], 'belum terbaca')} (SDK ${info['sdk'] ?? '?'})"),
              StatRow('CPU', '${info['cpu_cores'] ?? '?'} core'),
              StatRow('RAM', '${_bytes((info['ram_avail'] as num?) ?? 0)} bebas / '
                  '${_bytes((info['ram_total'] as num?) ?? 0)}'),
              StatRow('Uptime', info['uptime_ms'] == null ? '-'
                  : '${Duration(milliseconds: (info['uptime_ms'] as num).toInt()).inHours} jam'),
              const SizedBox(height: 10),
              SolidButton(
                label: 'Muat ulang info',
                icon: Icons.refresh,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: _loading ? null : _load,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ baterai & storage
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('baterai & penyimpanan', icon: Icons.battery_std),
              StatRow('Baterai', '${bat['level'] ?? '-'}%'
                  '${bat['charging'] == true ? ' (mengisi)' : ''}'),
              if (bat['temperature_c'] != null)
                StatRow('Suhu', '${bat['temperature_c']} °C'),
              StatRow('Storage internal',
                  '${_bytes((sto['internal_free'] as num?) ?? 0)} bebas / '
                  '${_bytes((sto['internal_total'] as num?) ?? 0)}',
                  valueColor: Ag.dim),
              StatRow('Folder aplikasi', (sto['app_files_dir'] ?? '-').toString(),
                  valueColor: Ag.dimmer),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ jaringan
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('jaringan', icon: Icons.wifi),
              StatRow('Status', _net['connected'] == true ? 'tersambung' : 'tidak ada',
                  valueColor: _net['connected'] == true ? Ag.sage : Ag.danger),
              StatRow('Tipe', ((_net['types'] as List?) ?? []).join(', ').ifEmpty('-')),
              StatRow('Internet', _net['validated'] == true ? 'valid' : '-'),
              StatRow('Wifi SSID', (_net['wifi_ssid'] ?? '').toString().ifEmpty(
                  (_net['wifi_note'] ?? '-').toString())),
              const SizedBox(height: 6),
              StreamBuilder<Map<String, dynamic>>(
                stream: MyosaAndroidBridge.instance.networkStream,
                builder: (context, snap) {
                  final d = snap.data;
                  return StatRow('Monitor',
                      d == null ? 'menunggu…' : (d['connected'] == true
                          ? 'langsung: ${d['wifi'] == true ? 'wifi' : ''}'
                          '${d['cellular'] == true ? ' seluler' : ''}'.trim()
                          : 'teputus'),
                      valueColor: Ag.dimmer);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ kamera & sensor
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kamera & sensor', icon: Icons.camera_alt_outlined),
              StatRow('Kamera', _cam['available'] == true ? 'tersedia' : 'tidak ada',
                  valueColor: _cam['available'] == true ? Ag.sage : Ag.danger),
              StatRow('Izin kamera', _cam['permission'] == true ? 'diberikan' : 'belum',
                  valueColor: _cam['permission'] == true ? Ag.sage : Ag.clay),
              StatRow('Jumlah sensor', _sensors.length.toString()),
              if (_sensors.isNotEmpty)
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: _sensors
                      .map((e) => Tag(
                            (e['type_name'] ?? e['name'] ?? '?').toString(),
                            color: Ag.dim,
                          ))
                      .take(14)
                      .toList(),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: SolidButton(
                    label: 'Ambil foto',
                    icon: Icons.photo_camera_outlined,
                    tone: BtnTone.ghost,
                    onPressed: _busy == null ? () => _run('camera') : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SolidButton(
                    label: 'Baca sensor',
                    icon: Icons.sensors,
                    tone: BtnTone.ghost,
                    onPressed: _busy == null ? () => _run('sensor') : null,
                  ),
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ izin & layanan
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('izin & layanan', icon: Icons.verified_user_outlined),
              if (_featureStatus.isNotEmpty) ...[
                const Text('STATUS FITUR NATIVE',
                    style: TextStyle(fontSize: 9.5, letterSpacing: 1, color: Ag.dimmer)),
                const SizedBox(height: 4),
                ..._featureStatus.entries
                    .where((e) => e.value is Map)
                    .take(8)
                    .map((e) {
                  final m = e.value as Map;
                  final st = (m['status'] ?? '').toString();
                  final label = switch (st) {
                    'granted' => 'Granted',
                    'not_granted' => 'Not granted',
                    'permission_required' => 'Permission required',
                    'unsupported' => 'Unsupported',
                    'temporarily_unavailable' => 'Temporarily unavailable',
                    _ => st.isEmpty ? '-' : st,
                  };
                  final color = switch (st) {
                    'granted' => Ag.sage,
                    'not_granted' || 'permission_required' => Ag.clay,
                    _ => Ag.dimmer,
                  };
                  return StatRow(e.key, label, valueColor: color);
                }),
                const SizedBox(height: 8),
              ],
              ...(_perms.entries
                  .where((e) => e.value is bool)
                  .map((e) => StatRow(
                        e.key,
                        e.value == true ? 'diberikan' : 'belum',
                        valueColor: e.value == true ? Ag.sage : Ag.dimmer,
                      ))),
              const SizedBox(height: 8),
              SolidButton(
                label: a11yOk ? 'Aksesibilitas aktif' : 'Buka Aksesibilitas',
                icon: Icons.accessibility_new,
                tone: a11yOk ? BtnTone.ghost : BtnTone.accent,
                expand: true,
                onPressed: s.openSettings,
              ),
              const SizedBox(height: 6),
              SolidButton(
                label: s.notifRunning ? 'Notifikasi aktif' : 'Izin Notifikasi',
                icon: Icons.notifications_none,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: s.openNotificationSettings,
              ),
              const SizedBox(height: 6),
              SolidButton(
                label: 'Pilih folder (SAF)',
                icon: Icons.folder_open,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: _busy == null ? () => _run('saf_pick') : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ aksi cepat
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('jalankan operasi native', icon: Icons.bolt_outlined),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _quick.map((e) {
                  final busy = _busy == e.$1;
                  final enabled = _busy == null;
                  return InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: enabled ? () => _run(e.$1) : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: Ag.field,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Ag.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (busy)
                            const SizedBox(
                              width: 10, height: 10,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: Ag.violet),
                            )
                          else
                            Icon(Icons.play_arrow,
                                size: 12, color: enabled ? Ag.violet : Ag.dimmer),
                          const SizedBox(width: 5),
                          Text(e.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: enabled ? Ag.text : Ag.dimmer,
                              )),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (_last != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Ag.field,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Ag.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(_last!.ok ? 'hasil' : 'gagal',
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: .8,
                                fontWeight: FontWeight.w700,
                                color: _last!.ok ? Ag.sage : Ag.danger,
                              )),
                          const Spacer(),
                          if (_last!.ok)
                            Text('exit ${_last!.exit}',
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 9.5,
                                    color: Ag.dimmer)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _last!.summary,
                        style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 11,
                          height: 1.45,
                          color: Ag.dim,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ kanal backend
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kanal backend', icon: Icons.cable_outlined),
              StatRow('Perangkat', s.model.isEmpty ? 'tidak diketahui' : s.model),
              StatRow('Android SDK', s.androidSdk == 0 ? '-' : s.androidSdk.toString()),
              StatRow('Server', s.connected ? 'tersambung' : 'terputus',
                  valueColor: s.connected ? Ag.sage : Ag.danger),
              if (s.statusText.isNotEmpty)
                StatRow('Status', s.statusText, valueColor: Ag.dimmer),
              const SizedBox(height: 10),
              SolidButton(
                label: s.connected ? 'Putuskan' : 'Sambungkan HP',
                icon: s.connected ? Icons.link_off : Icons.link,
                tone: s.connected ? BtnTone.ghost : BtnTone.accent,
                expand: true,
                onPressed: s.connected ? s.disconnect : s.connect,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ log
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('operasi terakhir', icon: Icons.receipt_long,
                  trailing: s.log.isEmpty
                      ? null
                      : Text('${s.log.length}',
                          style: const TextStyle(fontSize: 10, color: Ag.dimmer))),
              if (s.log.isEmpty)
                const Text('Belum ada operasi.',
                    style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ...s.log.take(30).map((l) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        l,
                        style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 10.5,
                          color: Ag.dim,
                          height: 1.4,
                        ),
                      ),
                    )),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ Termux (opsional)
        _TermuxOptional(service: s),

        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kesehatan jembatan native', icon: Icons.cable_rounded),
              if (_bridgeError.isNotEmpty)
                Text(_bridgeError,
                    style: const TextStyle(fontSize: 11.5, color: Ag.danger))
              else ...[
                StatRow('Channel', _val(_bridge['channel'], 'myosa/native')),
                StatRow('Operasi native', '${_bridge['native_ops'] ?? '?'}'),
                StatRow('Activity siap', _bridge['activity_ready'] == true ? 'ya' : 'belum'),
                StatRow('Android SDK', '${_bridge['android'] ?? '?'}'),
                StatRow('Versi aplikasi', _val(_bridge['app_version'], '?')),
                StatRow('Hasil', _val(_bridge['result'], '-')),
              ],
            ],
          ),
        ),

        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('latar belakang & ambil file',
                  icon: Icons.download_for_offline_outlined),
              SolidButton(
                label: _bgRunning
                    ? 'Hentikan latar belakang'
                    : 'Jalankan di latar belakang',
                icon: _bgRunning
                    ? Icons.stop_circle_outlined
                    : Icons.play_circle_outline,
                tone: _bgRunning ? BtnTone.ghost : BtnTone.accent,
                expand: true,
                onPressed: _busy == null ? _toggleBackground : null,
              ),
              if (_bgInfo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_bgInfo,
                      key: const ValueKey('bg-info'),
                      style: const TextStyle(fontSize: 11, color: Ag.dim)),
                ),
              const SizedBox(height: 10),
              SolidButton(
                label: 'Pilih folder & ambil file',
                icon: Icons.folder_open_outlined,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: _busy == null ? _pilihDanAmbilFile : null,
              ),
              if (_importInfo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_importInfo,
                      key: const ValueKey('import-info'),
                      style: const TextStyle(fontSize: 11, color: Ag.dim)),
                ),
            ],
          ),
        ),

        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('bersihkan cache', icon: Icons.cleaning_services_outlined),
              Text(
                _cacheInfo.isEmpty ? 'ketuk "Cek ukuran" untuk melihat cache' : _cacheInfo,
                key: const ValueKey('cache-info'),
                style: const TextStyle(fontSize: 11.5, color: Ag.dim),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: SolidButton(
                    label: 'Cek ukuran',
                    icon: Icons.sd_storage_outlined,
                    tone: BtnTone.ghost,
                    onPressed: _busy == null ? _cekCache : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SolidButton(
                    label: 'Bersihkan',
                    icon: Icons.delete_sweep_outlined,
                    tone: BtnTone.danger,
                    onPressed: _busy == null ? _bersihkanCache : null,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

/// Integrasi opsional: shell Linux Termux untuk backend sekunder.
/// BUKAN syarat kendali HP; disembunyikan di balik expander.
class _TermuxOptional extends StatefulWidget {
  const _TermuxOptional({required this.service});
  final DeviceService service;

  @override
  State<_TermuxOptional> createState() => _TermuxOptionalState();
}

class _TermuxOptionalState extends State<_TermuxOptional> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final t = TermuxApi.instance;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Icon(_open ? Icons.expand_less : Icons.expand_more, size: 16, color: Ag.dimmer),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text('Termux (opsional)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
                Tag(t.ready ? 'SIAP' : 'OPSIONAL', color: Ag.dimmer),
              ],
            ),
          ),
          if (_open) ...[
            const SizedBox(height: 8),
            const Text(
              'Kendali HP Myosa TIDAK butuh Termux. Bagian ini hanya untuk '
              'menjalankan shell Linux terpisah / backend sekunder di HP.',
              style: TextStyle(fontSize: 11.5, color: Ag.dimmer, height: 1.4),
            ),
            const SizedBox(height: 8),
            StatRow('Termux', t.installed ? 'terpasang' : 'tidak terpasang',
                valueColor: t.installed ? Ag.sage : Ag.dimmer),
            StatRow('RUN_COMMAND', t.runPermission ? 'diizinkan' : 'belum',
                valueColor: t.runPermission ? Ag.sage : Ag.dimmer),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: SolidButton(
                  label: 'Buka Termux',
                  icon: Icons.open_in_new,
                  tone: BtnTone.ghost,
                  onPressed: t.installed ? t.openTermux : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SolidButton(
                  label: 'Izin Termux',
                  icon: Icons.lock_open,
                  tone: BtnTone.ghost,
                  onPressed: t.openTermuxPermissionSettings,
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}

extension _IfEmpty on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

/// Helper kecil untuk menampilkan JSON mentah saat debug.
String prettyJson(Map<String, dynamic> m) =>
    const JsonEncoder.withIndent(' ').convert(m);
