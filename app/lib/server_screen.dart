import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'chat_controller.dart';
import 'failover.dart';
import 'theme.dart';

/// Tab Server: koneksi backend, monitoring nyata, failover, backend sekunder,
/// status layanan, dan log.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.controller, this.onChanged});
  final ChatController controller;
  final VoidCallback? onChanged;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _secondary = TextEditingController();
  final _port = TextEditingController();
  bool _busy = false;
  String _msg = '';
  ServerUsage? _usage;
  List<Map<String, String>> _services = [];
  String _log = '';

  @override
  void initState() {
    super.initState();
    _url.text = Api.instance.cfg.baseUrl;
    _token.text = Api.instance.cfg.token;
    FailoverManager.instance.addListener(_onFo);
    SecondaryBackend.instance.addListener(_onFo);
    _secondary.text = FailoverManager.instance.secondaryUrl;
    _port.text = SecondaryBackend.instance.port.toString();
    _refreshAll();
  }

  @override
  void dispose() {
    FailoverManager.instance.removeListener(_onFo);
    SecondaryBackend.instance.removeListener(_onFo);
    _url.dispose();
    _token.dispose();
    _secondary.dispose();
    _port.dispose();
    super.dispose();
  }

  void _onFo() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshAll() async {
    await _loadUsage();
    await _loadServices();
  }

  Future<void> _loadUsage() async {
    try {
      final r = await Api.instance.get('/api/usage');
      if (!mounted) return;
      setState(() => _usage = ServerUsage.fromJson(r));
    } catch (_) {
      if (mounted) setState(() => _usage = null);
    }
  }

  Future<void> _loadServices() async {
    const names = ['myosa-backend', 'nginx', 'caddy', 'ssh', 'fail2ban', 'ufw'];
    final out = <Map<String, String>>[];
    for (final n in names) {
      try {
        final r = await Api.instance.get('/api/services', {'name': n});
        out.add({'name': n, 'state': (r['active'] ?? '?').toString()});
      } catch (_) {
        out.add({'name': n, 'state': 'tidak diketahui'});
      }
    }
    if (mounted) setState(() => _services = out);
  }

  Future<void> _loadLog() async {
    try {
      final r = await Api.instance.get('/api/logs', {'service': 'myosa-backend', 'lines': '60'});
      if (mounted) setState(() => _log = (r['output'] ?? '').toString());
    } catch (e) {
      if (mounted) setState(() => _log = 'ERROR: $e');
    }
  }

  Future<void> _saveConnection() async {
    setState(() {
      _busy = true;
      _msg = '';
    });
    await Api.instance.saveConnection(baseUrl: _url.text, token: _token.text);
    await FailoverManager.instance.save(primary: _url.text);
    await widget.controller.connect();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = 'Tersimpan. Menyambung ulang...';
    });
    await _refreshAll();
    widget.onChanged?.call();
  }

  Future<void> _saveSecondary() async {
    await FailoverManager.instance.save(secondary: _secondary.text);
    final p = int.tryParse(_port.text.trim());
    if (p != null && p > 1024 && p < 65535) {
      await SecondaryBackend.instance.savePort(p);
    }
    if (!mounted) return;
    setState(() => _msg = 'Backend sekunder disimpan');
  }

  Future<void> _act(Future<String> Function() fn) async {
    setState(() {
      _busy = true;
      _msg = '';
    });
    final m = await fn();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = m;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fo = FailoverManager.instance;
    final sec = SecondaryBackend.instance;
    final u = _usage;

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 24),
      children: [
        // ------------------------------------------------ koneksi utama
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('backend utama', icon: Icons.dns_outlined),
              TextField(
                controller: _url,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(hintText: 'http://host:8787'),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _token,
                obscureText: true,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(hintText: 'token (X-Token)'),
              ),
              const SizedBox(height: 8),
              SolidButton(
                label: 'Simpan & sambung',
                icon: Icons.link,
                expand: true,
                busy: _busy,
                onPressed: _saveConnection,
              ),
              if (_msg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_msg, style: const TextStyle(fontSize: 11, color: Ag.dim)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ status nyata
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('status server', icon: Icons.monitor_heart_outlined,
                  trailing: InkWell(
                    onTap: _refreshAll,
                    child: const Icon(Icons.refresh, size: 14, color: Ag.dimmer),
                  )),
              if (u == null)
                const Text('Tidak bisa membaca /api/usage',
                    style: TextStyle(fontSize: 11.5, color: Ag.danger))
              else ...[
                StatRow('Host', u.host),
                StatRow('OS', u.os),
                StatRow('Kernel', u.kernel),
                StatRow('Uptime', u.uptime),
                StatRow('Load', '${u.load}  ·  ${u.cpu} core'),
                StatRow('Memori', '${u.memUsed}/${u.memTotal} MB'),
                StatRow('Disk', '${u.diskUsed} / ${u.diskTotal}'),
                const SizedBox(height: 6),
                _Bar(label: 'mem', pct: u.memPct),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ failover
        Panel(
          accentBorder: fo.usingSecondary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('failover', icon: Icons.swap_horiz,
                  trailing: Tag(fo.usingSecondary ? 'SEKUNDER' : 'UTAMA',
                      color: fo.usingSecondary ? Ag.clay : Ag.sage)),
              _HealthRow(h: fo.lastPrimary, fallback: 'utama'),
              _HealthRow(h: fo.lastSecondary, fallback: 'sekunder'),
              const SizedBox(height: 6),
              StatRow('Pemeriksaan', '${fo.checks}× · gagal berturut ${fo.failures}'),
              StatRow('Kejadian', fo.lastEvent, valueColor: Ag.dimmer),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: fo.autoFailover,
                onChanged: (v) => fo.save(auto: v),
                title: const Text('Failover otomatis', style: TextStyle(fontSize: 12.5)),
                subtitle: const Text(
                  'pindah ke sekunder setelah 2 pemeriksaan gagal; tidak pindah saat agent bekerja',
                  style: TextStyle(fontSize: 11, color: Ag.dimmer),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Periksa',
                      icon: Icons.network_check,
                      tone: BtnTone.ghost,
                      onPressed: () => fo.tick(force: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: fo.usingSecondary ? 'Ke utama' : 'Ke sekunder',
                      icon: Icons.swap_horiz,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(() async {
                        final m = await fo.switchTo(!fo.usingSecondary);
                        await widget.controller.connect();
                        widget.onChanged?.call();
                        return m;
                      }),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ sekunder
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('backend sekunder (Termux)',
                  icon: Icons.phone_android,
                  trailing: Tag(sec.installed ? 'TERPASANG' : 'BELUM',
                      color: sec.installed ? Ag.sage : Ag.dimmer)),
              TextField(
                controller: _secondary,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(
                  hintText: 'http://127.0.0.1:8788',
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                      decoration: const InputDecoration(hintText: 'port'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Simpan',
                      tone: BtnTone.ghost,
                      onPressed: _saveSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Backend sekunder berjalan di dalam Termux pada HP. Android dapat '
                'menghentikan proses background kapan saja; aplikasi hanya melaporkan '
                'status yang benar-benar terbaca, bukan menjanjikan server selalu hidup.',
                style: TextStyle(fontSize: 11, color: Ag.dimmer, height: 1.45),
              ),
              const SizedBox(height: 8),
              StatRow('Status', sec.status),
              if (sec.log.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 90),
                  child: SingleChildScrollView(
                    child: Text(sec.log,
                        style: const TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 10,
                            color: Ag.dimmer,
                            height: 1.4)),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Install',
                      icon: Icons.download,
                      busy: sec.busy,
                      onPressed: () => _act(sec.installTermux),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Start',
                      icon: Icons.play_arrow,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.start),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Stop',
                      icon: Icons.stop,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.stop),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Cek health',
                      icon: Icons.health_and_safety,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(() async {
                        await sec.refreshHealth();
                        return sec.status;
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Lihat log',
                      icon: Icons.receipt_long,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.refreshLog),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ layanan
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('layanan', icon: Icons.settings_suggest_outlined),
              if (_services.isEmpty)
                const Text('Belum dimuat.', style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ..._services.map((s) {
                  final aktif = s['state'] == 'active';
                  return StatRow(s['name']!, s['state']!,
                      valueColor: aktif ? Ag.sage : Ag.dimmer);
                }),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ log
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('log backend', icon: Icons.article_outlined,
                  trailing: InkWell(
                    onTap: _loadLog,
                    child: const Icon(Icons.refresh, size: 14, color: Ag.dimmer),
                  )),
              if (_log.isEmpty)
                const Text('Tekan ikon segarkan untuk membaca log.',
                    style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    child: Text(_log,
                        style: const TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 10,
                            color: Ag.dim,
                            height: 1.4)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({required this.h, required this.fallback});
  final BackendHealth? h;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final ok = h?.ok == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle_outline : Icons.radio_button_unchecked,
              size: 13, color: ok ? Ag.sage : (h == null ? Ag.dimmer : Ag.danger)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${h?.name ?? fallback}  ${h?.url ?? '-'}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: Ag.mono, fontSize: 10.5, color: Ag.dim),
            ),
          ),
          Text(
            h == null ? 'belum dicek' : (ok ? '${h!.ms}ms' : h!.detail),
            style: TextStyle(
                fontSize: 10,
                color: ok ? Ag.sage : Ag.dimmer),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.pct});
  final String label;
  final double pct;

  @override
  Widget build(BuildContext context) {
    final c = pct > .9 ? Ag.danger : (pct > .75 ? Ag.clay : Ag.violet);
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(label,
              style: const TextStyle(fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: pct.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: Ag.line,
              valueColor: AlwaysStoppedAnimation(c),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text('${(pct * 100).round()}%',
            style: const TextStyle(fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
      ],
    );
  }
}
