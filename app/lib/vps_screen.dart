import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'failover.dart';
import 'theme.dart';

/// Halaman VPS Server: konfigurasi koneksi, tes, health, runtime, latensi.
///
/// Backend utama = VPS. Token tidak pernah ditampilkan (hanya status terisi).
class VpsScreen extends StatefulWidget {
  const VpsScreen({super.key, required this.controller, this.onChanged});
  final dynamic controller;
  final VoidCallback? onChanged;

  @override
  State<VpsScreen> createState() => _VpsScreenState();
}

class _VpsScreenState extends State<VpsScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _busy = false;
  bool _testing = false;
  String _msg = '';
  Map<String, dynamic>? _info;
  ServerUsage? _usage;
  int _latency = 0;

  @override
  void initState() {
    super.initState();
    _url.text = Api.instance.cfg.baseUrl;
    _token.text = Api.instance.cfg.token;
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!Api.instance.cfg.isReady) return;
    setState(() => _busy = true);
    try {
      final t0 = DateTime.now();
      final info = await Api.instance.get('/api/info');
      final lat = DateTime.now().difference(t0).inMilliseconds;
      ServerUsage? usage;
      try {
        usage = ServerUsage.fromJson(await Api.instance.get('/api/usage'));
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _info = info;
        _usage = usage;
        _latency = lat;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _msg = 'Gagal: $e';
      });
    }
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _msg = '';
    });
    final h = await FailoverManager.instance.check('vps', _url.text);
    final t0 = DateTime.now();
    String runtime = '-';
    String version = '-';
    if (h.ok) {
      try {
        final info = await Api.instance.get('/api/info');
        version = (info['version'] ?? '-').toString();
        runtime = (info['provider'] as Map?)?['model']?.toString() ?? '-';
      } catch (_) {
        runtime = 'butuh token benar';
      }
    }
    final lat = DateTime.now().difference(t0).inMilliseconds;
    if (!mounted) return;
    setState(() {
      _testing = false;
      _latency = h.ms;
      _msg = h.ok
          ? 'VPS sehat (${h.ms}ms). ${h.detail}'
          : 'VPS tidak sehat: ${h.detail}';
      if (h.ok) {
        _info = {
          'version': version,
          'runtime': runtime,
          'hostname': Uri.tryParse(_url.text)?.host ?? '-',
        };
      }
      // simpan hasil untuk indikator failover
      FailoverManager.instance.lastPrimary = h;
      FailoverManager.instance.primaryUrl = _url.text.trim();
    });
    if (lat > 0) return;
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _msg = '';
    });
    await Api.instance.saveConnection(baseUrl: _url.text, token: _token.text);
    await FailoverManager.instance.save(primary: _url.text);
    try {
      await widget.controller.connect();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = 'Tersimpan. Menyambung ulang ke VPS...';
    });
    await _load();
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final fo = FailoverManager.instance;
    final info = _info;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        Panel(
          accentBorder: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('koneksi VPS',
                  icon: Icons.cloud_outlined,
                  trailing: Tag(fo.usingSecondary ? 'SEKUNDER AKTIF' : 'UTAMA',
                      color: fo.usingSecondary ? Ag.clay : Ag.sage)),
              TextField(
                controller: _url,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(
                    hintText: 'https://167.71.223.167.nip.io'),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _token,
                obscureText: true,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(hintText: 'token (X-Token)'),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Api.instance.cfg.token.isEmpty ? Icons.lock_open : Icons.lock,
                    size: 11,
                    color: Api.instance.cfg.token.isEmpty ? Ag.clay : Ag.sage,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    Api.instance.cfg.token.isEmpty
                        ? 'token belum diisi'
                        : 'token tersimpan (tidak ditampilkan)',
                    style: const TextStyle(fontSize: 10.5, color: Ag.dimmer),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Simpan & sambung',
                      icon: Icons.link,
                      busy: _busy,
                      onPressed: _save,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Tes koneksi',
                      icon: Icons.network_check,
                      tone: BtnTone.ghost,
                      busy: _testing,
                      onPressed: _test,
                    ),
                  ),
                ],
              ),
              if (_msg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_msg,
                    style: TextStyle(
                        fontSize: 11,
                        color: _msg.startsWith('VPS sehat') || _msg.startsWith('Tersimpan')
                            ? Ag.sage
                            : Ag.danger)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('status backend', icon: Icons.monitor_heart_outlined,
                  trailing: InkWell(
                    onTap: _load,
                    child: const Icon(Icons.refresh, size: 14, color: Ag.dimmer),
                  )),
              if (info == null)
                const Text('Belum terhubung. Isi URL + token lalu simpan.',
                    style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else ...[
                StatRow('Versi backend', (info['version'] ?? '-').toString()),
                StatRow('Hostname', (info['hostname'] ?? '-').toString()),
                StatRow('Model runtime',
                    (info['runtime'] ??
                            (info['provider'] as Map?)?['model'] ??
                            '-')
                        .toString()),
                StatRow('Latensi', '$_latency ms',
                    valueColor: _latency < 400 ? Ag.sage : Ag.clay),
                StatRow('Autentikasi', Api.instance.cfg.token.isEmpty ? 'belum' : 'aktif',
                    valueColor: Api.instance.cfg.token.isEmpty ? Ag.danger : Ag.sage),
              ],
            ],
          ),
        ),
        if (_usage != null) ...[
          const SizedBox(height: 10),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('resource VPS', icon: Icons.speed),
                StatRow('Host', _usage!.host),
                StatRow('OS', _usage!.os),
                StatRow('Load', '${_usage!.load} · ${_usage!.cpu} core'),
                StatRow('Memori', '${_usage!.memUsed}/${_usage!.memTotal} MB'),
                StatRow('Disk', '${_usage!.diskUsed} / ${_usage!.diskTotal}'),
                StatRow('Uptime', _usage!.uptime),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: _usage!.memPct.clamp(0.0, 1.0),
                    minHeight: 4,
                    backgroundColor: Ag.line,
                    valueColor: const AlwaysStoppedAnimation(Ag.violet),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('failover', icon: Icons.swap_horiz),
              StatRow('Backend aktif', fo.usingSecondary ? 'sekunder' : 'VPS (utama)',
                  valueColor: fo.usingSecondary ? Ag.clay : Ag.sage),
              StatRow('Pemeriksaan', '${fo.checks}× · gagal ${fo.failures}'),
              StatRow('Kejadian', fo.lastEvent, valueColor: Ag.dimmer),
              const SizedBox(height: 8),
              SolidButton(
                label: fo.usingSecondary ? 'Kembali ke VPS' : 'Paksa ke sekunder',
                icon: Icons.swap_horiz,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: () async {
                  final m = await fo.switchTo(!fo.usingSecondary);
                  try {
                    await widget.controller.connect();
                  } catch (_) {}
                  if (!mounted) return;
                  setState(() => _msg = m);
                  widget.onChanged?.call();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
