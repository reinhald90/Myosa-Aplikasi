import 'package:flutter/material.dart';

import 'api.dart';
import 'myosa_android_bridge.dart';
import 'theme.dart';

/// Cache v8.2.0 — dukungan penuh cache_stats / cache_clean.
///
/// Menampilkan dua sumber NYATA:
///   * HP     : cache_stats / cache_clean native (MyosaCacheCleaner) —
///              bagian yang tidak ada diberi alasan, bukan "0 byte" tanpa penjelasan.
///   * Server : ukuran folder data Myosa di server (diukur di server).
///
/// Tombol "Bersihkan" selalu meminta konfirmasi dulu dan menampilkan
/// hasil nyata (byte & berkas yang dibebaskan).
class CacheScreen extends StatefulWidget {
  const CacheScreen({super.key});

  @override
  State<CacheScreen> createState() => _CacheScreenState();
}

class _CacheScreenState extends State<CacheScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _err;
  String _status = '';
  Map<String, dynamic> _server = {};
  Map<String, dynamic> _phone = {};
  String _phoneError = '';
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    // 1) HP: langsung lewat jembatan native (data asli perangkat).
    final ph = await MyosaAndroidBridge.instance.cacheStats();
    // 2) Server: lewat backend (angka diukur di server).
    Map<String, dynamic> srv = {};
    List<Map<String, dynamic>> hist = [];
    String err = '';
    try {
      final d = await Api.instance.get('/api/cache', {'source': 'server'});
      srv = (d['server'] as Map?)?.cast<String, dynamic>() ?? {};
      hist = (d['history'] as List? ?? [])
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
    } catch (e) {
      err = '$e';
    }
    if (!mounted) return;
    setState(() {
      _server = srv;
      _history = hist;
      _phone = ph.ok ? ph.data : {};
      _phoneError = ph.ok ? '' : (ph.error ?? 'gagal membaca cache HP');
      _err = err.isEmpty ? null : err;
      _loading = false;
    });
  }

  String _size(num? b) {
    final v = (b ?? 0).toDouble();
    if (v >= 1024 * 1024 * 1024) return '${(v / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    if (v >= 1024 * 1024) return '${(v / (1024 * 1024)).toStringAsFixed(2)} MB';
    if (v >= 1024) return '${(v / 1024).toStringAsFixed(1)} KB';
    return '${v.toInt()} B';
  }

  Future<void> _bersihkanPhone(String which) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text('Bersihkan cache HP ($which)?', style: const TextStyle(fontSize: 15)),
        content: const Text(
            'Hanya cache aplikasi Myosa yang dihapus. Sesi, pengaturan, dan data '
            'aplikasi lain tidak disentuh.',
            style: TextStyle(fontSize: 12.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Bersihkan')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _status = 'Membersihkan cache HP…';
    });
    final r = await MyosaAndroidBridge.instance.cacheClean(which: which);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = r.ok
          ? 'HP dibersihkan: ${r.data['freed_files'] ?? 0} berkas, '
              '${_size(r.data['freed_bytes'] as num?)}'
          : 'Gagal membersihkan HP: ${r.error ?? '-'}';
    });
    await _muat();
  }

  Future<void> _bersihkanServer(String which) async {
    setState(() {
      _busy = true;
      _status = 'Membersihkan cache server ($which)…';
    });
    try {
      final r = await Api.instance.post('/api/cache/clean',
          {'which': which, 'source': 'server'});
      final s = (r['server'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Server: ${s['result'] ?? '-'}';
      });
      await _muat();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Gagal membersihkan server: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet));
    }
    final phoneParts = ((_phone['parts'] as List?) ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final serverParts = ((_server['parts'] as List?) ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();

    return RefreshIndicator(
      onRefresh: _muat,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_status,
                  key: const ValueKey('cache-status'),
                  style: const TextStyle(fontSize: 11.5, color: Ag.cyan)),
            ),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Backend: $_err',
                  style: const TextStyle(fontSize: 11.5, color: Ag.clay)),
            ),

          // ------------------------------------------------------ HP
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('cache hp (cache_stats)', icon: Icons.phone_android),
                if (_phoneError.isNotEmpty)
                  Text(_phoneError,
                      key: const ValueKey('cache-phone-error'),
                      style: const TextStyle(fontSize: 12, color: Ag.clay))
                else ...[
                  Text(
                    '${_size(_phone['total_bytes'] as num?)} · '
                    '${_phone['total_files'] ?? 0} berkas',
                    key: const ValueKey('cache-phone-total'),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600, color: Ag.text),
                  ),
                  const SizedBox(height: 8),
                  ...phoneParts.map((p) => _partRow(p)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    SolidButton(
                      label: 'Bersihkan semua',
                      icon: Icons.delete_sweep_outlined,
                      tone: BtnTone.danger,
                      onPressed: _busy ? null : () => _bersihkanPhone('all'),
                    ),
                    SolidButton(
                      label: 'Cache saja',
                      icon: Icons.cleaning_services_outlined,
                      tone: BtnTone.ghost,
                      onPressed: _busy ? null : () => _bersihkanPhone('cache'),
                    ),
                    SolidButton(
                      label: 'Muat ulang',
                      icon: Icons.refresh,
                      tone: BtnTone.ghost,
                      onPressed: _busy ? null : _muat,
                    ),
                  ]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ------------------------------------------------------ server
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('cache server (nyata di disk)', icon: Icons.dns_outlined),
                Text(
                  '${_size(_server['total_bytes'] as num?)} · '
                  '${_server['total_files'] ?? 0} berkas',
                  key: const ValueKey('cache-server-total'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600, color: Ag.text),
                ),
                const SizedBox(height: 8),
                ...serverParts.map((p) => _partRow(p)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  SolidButton(
                    label: 'Bersihkan export & backup',
                    icon: Icons.delete_outline,
                    tone: BtnTone.ghost,
                    onPressed: _busy ? null : () => _bersihkanServer('all'),
                  ),
                  SolidButton(
                    label: 'Muat ulang',
                    icon: Icons.refresh,
                    tone: BtnTone.ghost,
                    onPressed: _busy ? null : _muat,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // ------------------------------------------------------ riwayat
          if (_history.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel('riwayat cache', icon: Icons.history),
                  ..._history.take(8).map((h) {
                    final t = DateTime.fromMillisecondsSinceEpoch(
                        ((h['at'] as num?)?.toInt() ?? 0) * 1000);
                    final jam = '${t.day}/${t.month} '
                        '${t.hour.toString().padLeft(2, '0')}:'
                        '${t.minute.toString().padLeft(2, '0')}';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(
                        '$jam · ${h['op']} (${h['source']}) · '
                        '${h['ok'] == true ? 'ok' : 'gagal'}'
                        '${h['freed_bytes'] != null ? ' · bebas ${_size(h['freed_bytes'] as num?)}' : ''}'
                        '${h['total_bytes'] != null ? ' · ${_size(h['total_bytes'] as num?)}' : ''}',
                        style: const TextStyle(fontSize: 11, color: Ag.dim),
                      ),
                    );
                  }),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _partRow(Map<String, dynamic> p) {
    final note = (p['note'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((p['name'] ?? '-').toString(),
                    style: const TextStyle(fontSize: 12, color: Ag.text)),
                if (note.isNotEmpty)
                  Text(note,
                      style: const TextStyle(fontSize: 10, color: Ag.dimmer)),
              ],
            ),
          ),
          Text(
            '${_size(p['bytes'] as num?)} · ${p['files'] ?? 0}',
            style: const TextStyle(
                fontFamily: Ag.mono, fontSize: 11, color: Ag.dim),
          ),
        ],
      ),
    );
  }
}
