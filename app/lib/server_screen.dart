import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat_controller.dart';
import 'theme.dart';

/// Pengaturan koneksi ke backend. Ini yang membuat pindah VPS cukup
/// mengganti alamat di sini — tanpa build ulang aplikasi.
class ServerScreen extends StatefulWidget {
  const ServerScreen({super.key, required this.controller, required this.onChanged});
  final ChatController controller;
  final VoidCallback onChanged;

  @override
  State<ServerScreen> createState() => _ServerScreenState();
}

class _ServerScreenState extends State<ServerScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _session = TextEditingController();

  bool _busy = false;
  String? _msg;
  bool _ok = true;
  Map<String, dynamic>? _info;
  Map<String, dynamic>? _sys;

  @override
  void initState() {
    super.initState();
    _url.text = Api.instance.cfg.baseUrl;
    _token.text = Api.instance.cfg.token;
    _session.text = Api.instance.cfg.sessionId;
    if (Api.instance.cfg.isReady) _muatInfo();
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _session.dispose();
    super.dispose();
  }

  String _rapikan(String v) {
    var s = v.trim();
    if (s.isEmpty) return s;
    if (!s.startsWith('http://') && !s.startsWith('https://')) s = 'http://$s';
    return s.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> _simpanDanUji() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final url = _rapikan(_url.text);
      if (url.isEmpty) throw 'Alamat server masih kosong.';
      if (_token.text.trim().isEmpty) throw 'Token masih kosong.';

      final sebelum = Api.instance.cfg.baseUrl;
      final sebelumToken = Api.instance.cfg.token;
      final sebelumSesi = Api.instance.cfg.sessionId;

      await Api.instance.saveConnection(
        baseUrl: url,
        token: _token.text.trim(),
        sessionId: _session.text.trim().isEmpty ? 'default' : _session.text.trim(),
      );

      final health = await Api.instance.get('/health');
      if (health['ok'] != true) throw 'Server menjawab tetapi bukan backend Myosa.';

      await _muatInfo();

      if (sebelum != url || sebelumToken != _token.text.trim() || sebelumSesi != Api.instance.cfg.sessionId) {
        await widget.controller.disconnect();
        await widget.controller.connect();
        widget.onChanged();
      }

      setState(() {
        _msg = 'Tersambung ke ${health['app']} v${health['version'] ?? '?'} (${health['host']}).';
        _ok = true;
      });
    } catch (e) {
      setState(() {
        _msg = '$e';
        _ok = false;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _muatInfo() async {
    try {
      final info = await Api.instance.get('/api/info');
      final sys = await Api.instance.get('/api/system');
      if (!mounted) return;
      setState(() {
        _info = info;
        _sys = sys;
      });
    } catch (_) {
      // diamkan; pesan utama sudah ditangani pemanggil
    }
  }

  Future<void> _salinToken() async {
    try {
      final t = await _mintaToken();
      if (t == null) return;
      _token.text = t;
      await Clipboard.setData(ClipboardData(text: t));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Token disalin. Tekan "Simpan & Uji".')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<String?> _mintaToken() async {
    final t = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Token backend', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: t,
          autofocus: true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
          decoration: const InputDecoration(hintText: 'tempel token…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, t.text.trim()), child: const Text('Pakai')),
        ],
      ),
    );
  }

  Widget _baris(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(label,
                style: const TextStyle(fontSize: 11, color: Ag.dimmer, letterSpacing: .3)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 11, color: Ag.dim, fontFamily: 'monospace', height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prov = (_info?['provider'] as Map?)?.cast<String, dynamic>() ?? {};
    final mem = (_sys?['mem'] as Map?)?.cast<String, dynamic>() ?? {};
    final disk = (_sys?['disk'] as Map?)?.cast<String, dynamic>() ?? {};
    final load = (_sys?['load'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('koneksi backend'),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Alamat server',
                  hintText: 'http://167.71.223.167:8787',
                  prefixIcon: Icon(Icons.dns_outlined, size: 18, color: Ag.dimmer),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _token,
                obscureText: false,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: InputDecoration(
                  labelText: 'Token',
                  hintText: 'isi token dari token.txt server',
                  prefixIcon: const Icon(Icons.key_rounded, size: 17, color: Ag.dimmer),
                  suffixIcon: IconButton(
                    onPressed: _salinToken,
                    icon: const Icon(Icons.content_paste_rounded, size: 16, color: Ag.dimmer),
                    tooltip: 'Tempel token',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _session,
                decoration: const InputDecoration(
                  labelText: 'ID sesi',
                  hintText: 'default',
                  prefixIcon: Icon(Icons.tag_rounded, size: 17, color: Ag.dimmer),
                ),
              ),
              const SizedBox(height: 14),
              SolidButton(
                label: 'Simpan & Uji',
                icon: Icons.wifi_tethering_rounded,
                busy: _busy,
                expand: true,
                onPressed: _simpanDanUji,
              ),
              if (_msg != null) ...[
                const SizedBox(height: 11),
                Text(_msg!,
                    style: TextStyle(fontSize: 11.5, color: _ok ? Ag.sage : Ag.danger, height: 1.5)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('pindah vps'),
              const Text(
                'Backend bisa dipasang di VPS mana pun. Cukup ganti alamat di atas — '
                'aplikasi tidak perlu dibangun ulang.',
                style: TextStyle(fontSize: 12, color: Ag.dim, height: 1.55),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: Ag.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Ag.line),
                ),
                child: const Text(
                  'cd /opt/myosa-backend\n'
                  'python3 -m venv .venv && . .venv/bin/activate\n'
                  'pip install -r requirements.txt\n'
                  'uvicorn main:app --host 127.0.0.1 --port 8787\n'
                  'cat ~/.myosa-app/token.txt   # salin token ke app',
                  style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: Ag.sage, height: 1.6),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Backend sengaja hanya bind ke 127.0.0.1. Untuk diakses dari HP, '
                'pakai SSH tunnel, WireGuard/Tailscale, atau reverse proxy HTTPS.',
                style: TextStyle(fontSize: 11, color: Ag.dimmer, height: 1.5),
              ),
            ],
          ),
        ),
        if (_info != null) ...[
          const SizedBox(height: 14),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('status server'),
                _baris('Host', (_info?['hostname'] ?? '-').toString()),
                _baris('OS', (_info?['os'] ?? '-').toString()),
                _baris('Folder', (_info?['workdir'] ?? '-').toString()),
                _baris('Provider', '${prov['name'] ?? '-'} · ${prov['model'] ?? 'belum dipilih'}'),
                _baris('API key', prov['has_key'] == true ? (prov['api_key_masked'] ?? 'tersimpan').toString() : 'belum diisi'),
                if (mem.isNotEmpty)
                  _baris('Memori', '${mem['available_mb'] ?? '?'} MB bebas dari ${mem['total_mb'] ?? '?'} MB'),
                if (disk.isNotEmpty)
                  _baris('Disk', '${disk['free_gb'] ?? '?'} GB bebas dari ${disk['total_gb'] ?? '?'} GB'),
                if (load.isNotEmpty)
                  _baris('Load', load.map((e) => (e as num).toStringAsFixed(2)).join(' · ')),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('sesi'),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await widget.controller.disconnect();
                        await widget.controller.connect();
                        widget.onChanged();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Sambung ulang', style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Ag.line),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final id = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
                        _session.text = 'sesi-$id';
                        await Api.instance.saveConnection(sessionId: _session.text);
                        await widget.controller.disconnect();
                        await widget.controller.connect();
                        widget.onChanged();
                      },
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Sesi baru', style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Ag.line),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
