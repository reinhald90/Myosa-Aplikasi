import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Fitur baru Myosa App v3.0.0 (10 fitur).
///
/// Satu layar dengan tab:
///   MCP · Persona · Memori · Jadwal · Webhook · Cari · Statistik ·
///   Backup · Vault · Izin Alat
///
/// Semua data diambil dari backend /api/* (v3.0.0); layar ini hanya UI.
class FeaturesScreen extends StatefulWidget {
  const FeaturesScreen({super.key, this.sessionId = 'default'});
  final String sessionId;

  @override
  State<FeaturesScreen> createState() => _FeaturesScreenState();
}

class _FeaturesScreenState extends State<FeaturesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  bool _loading = true;
  String? _err;

  List<Map<String, dynamic>> _mcp = [];
  List<Map<String, dynamic>> _personas = [];
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _webhooks = [];
  List<Map<String, dynamic>> _backups = [];
  List<Map<String, dynamic>> _vault = [];
  Map<String, dynamic> _perms = {};
  Map<String, dynamic> _memory = {};
  Map<String, dynamic> _stats = {};
  String _personaAktif = 'default';

  final _q = TextEditingController();
  List<Map<String, dynamic>> _hasilCari = [];
  bool _mencari = false;

  static const _tabs = [
    'MCP', 'Persona', 'Memori', 'Jadwal', 'Webhook',
    'Cari', 'Statistik', 'Backup', 'Vault', 'Izin',
  ];

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: _tabs.length, vsync: this);
    _muat();
  }

  @override
  void dispose() {
    _tab.dispose();
    _q.dispose();
    super.dispose();
  }

  Future<void> _muat() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final mcp = await Api.instance.get('/api/mcp');
      final per = await Api.instance.get('/api/personas');
      final sch = await Api.instance.get('/api/schedules');
      final wh = await Api.instance.get('/api/webhooks');
      final bk = await Api.instance.get('/api/backups');
      final vt = await Api.instance.get('/api/vault');
      final tp = await Api.instance.get('/api/tool-perms');
      final mem = await Api.instance.get('/api/memory/${widget.sessionId}');
      final st = await Api.instance.get('/api/stats');
      final set = await Api.instance.get('/api/settings', {'session_id': widget.sessionId});
      if (!mounted) return;
      setState(() {
        _mcp = _rows(mcp['servers']);
        _personas = _rows(per['personas']);
        _schedules = _rows(sch['schedules']);
        _webhooks = _rows(wh['webhooks']);
        _backups = _rows(bk['backups']);
        _vault = _rows(vt['keys']);
        _perms = (tp['perms'] as Map?)?.cast<String, dynamic>() ?? {};
        _memory = (mem as Map).cast<String, dynamic>();
        _stats = (st as Map).cast<String, dynamic>();
        _personaAktif = (set['persona'] ?? 'default').toString();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _loading = false;
      });
    }
  }

  static List<Map<String, dynamic>> _rows(dynamic v) =>
      (v as List? ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _toast(String msg) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  // ---------------------------------------------------------------- aksi MCP
  Future<void> _tambahMcp() async {
    final name = TextEditingController();
    final cmd = TextEditingController(text: 'npx');
    final args = TextEditingController(text: '-y @modelcontextprotocol/server-filesystem /root');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Tambah server MCP (stdio)', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama')),
            const SizedBox(height: 8),
            TextField(controller: cmd, decoration: const InputDecoration(labelText: 'Command')),
            const SizedBox(height: 8),
            TextField(
                controller: args,
                decoration: const InputDecoration(labelText: 'Argumen (pisah spasi)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/mcp', {
          'name': name.text.trim(),
          'transport': 'stdio',
          'command': cmd.text.trim(),
          'args': args.text.trim().isEmpty ? <String>[] : args.text.trim().split(RegExp(r'\s+')),
        });
        await _muat();
        await _toast('Server MCP ditambahkan');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  Future<void> _cekMcp() async {
    try {
      final r = await Api.instance.get('/api/mcp/status');
      final rows = _rows(r['servers']);
      final ok = rows.where((e) => e['ok'] == true).length;
      await _toast('$ok/${rows.length} server MCP tersambung');
      await _muat();
    } catch (e) {
      await _toast('Gagal: $e');
    }
  }

  // ---------------------------------------------------------------- aksi persona
  Future<void> _pakaiPersona(String name) async {
    try {
      await Api.instance.post('/api/personas/use',
          {'session_id': widget.sessionId, 'persona': name});
      setState(() => _personaAktif = name);
      await _toast('Persona aktif: $name');
    } catch (e) {
      await _toast('Gagal: $e');
    }
  }

  Future<void> _tambahPersona() async {
    final name = TextEditingController();
    final desc = TextEditingController();
    final prompt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Persona baru', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama')),
            const SizedBox(height: 8),
            TextField(controller: desc, decoration: const InputDecoration(labelText: 'Deskripsi')),
            const SizedBox(height: 8),
            TextField(
                controller: prompt,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Instruksi persona')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/personas', {
          'name': name.text.trim(),
          'desc': desc.text.trim(),
          'prompt': prompt.text.trim(),
        });
        await _muat();
        await _toast('Persona disimpan');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  // ---------------------------------------------------------------- memori
  Future<void> _simpanMemori() async {
    final c = TextEditingController(text: (_memory['summary'] ?? '').toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Memori percakapan', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: c,
          maxLines: 8,
          decoration: const InputDecoration(
              labelText: 'Ringkasan (dipakai sebagai konteks tiap giliran)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/memory/${widget.sessionId}', {'summary': c.text});
        await _muat();
        await _toast('Memori disimpan');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  // ---------------------------------------------------------------- jadwal
  Future<void> _tambahJadwal() async {
    final name = TextEditingController(text: 'Ringkasan pagi');
    final cron = TextEditingController(text: '0 9 * * *');
    final prompt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Jadwal tugas (cron)', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama')),
            const SizedBox(height: 8),
            TextField(controller: cron, decoration: const InputDecoration(labelText: 'Cron 5 field')),
            const SizedBox(height: 8),
            TextField(
                controller: prompt,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Perintah untuk agent')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/schedules', {
          'name': name.text.trim(),
          'cron': cron.text.trim(),
          'prompt': prompt.text.trim(),
          'session_id': widget.sessionId,
        });
        await _muat();
        await _toast('Jadwal disimpan');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  // ---------------------------------------------------------------- webhook
  Future<void> _tambahWebhook() async {
    final name = TextEditingController(text: 'Webhook');
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Webhook keluar', style: TextStyle(fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama')),
          const SizedBox(height: 8),
          TextField(
              controller: url,
              decoration: const InputDecoration(labelText: 'URL http/https')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/webhooks', {
          'name': name.text.trim(),
          'url': url.text.trim(),
          'events': ['done', 'schedule', 'test'],
        });
        await _muat();
        await _toast('Webhook disimpan');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  // ---------------------------------------------------------------- cari
  Future<void> _cari() async {
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() => _mencari = true);
    try {
      final r = await Api.instance.get('/api/search', {'q': q});
      if (!mounted) return;
      setState(() => _hasilCari = _rows(r['results']));
    } catch (e) {
      await _toast('Gagal: $e');
    } finally {
      if (mounted) setState(() => _mencari = false);
    }
  }

  // ---------------------------------------------------------------- backup
  Future<void> _buatBackup() async {
    try {
      final r = await Api.instance.post('/api/backups', {});
      await _muat();
      await _toast('Backup dibuat: ${r['file']}');
    } catch (e) {
      await _toast('Gagal: $e');
    }
  }

  Future<void> _restore(String file) async {
    try {
      final r = await Api.instance.post('/api/backups/restore', {'file': file});
      await _muat();
      await _toast('Dipulihkan: ${(r['restored'] as List? ?? []).join(', ')}');
    } catch (e) {
      await _toast('Gagal: $e');
    }
  }

  // ---------------------------------------------------------------- vault
  Future<void> _tambahVault() async {
    final name = TextEditingController();
    final value = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Kunci API (vault)', style: TextStyle(fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama kunci')),
          const SizedBox(height: 8),
          TextField(
              controller: value,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Nilai (disimpan di server)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/vault', {'name': name.text.trim(), 'value': value.text.trim()});
        await _muat();
        await _toast('Kunci disimpan di vault');
      } catch (e) {
        await _toast('Gagal: $e');
      }
    }
  }

  Future<void> _setPerm(String tool, String mode) async {
    try {
      await Api.instance.post('/api/tool-perms', {'tool': tool, 'mode': mode});
      await _muat();
      await _toast('Izin $tool: $mode');
    } catch (e) {
      await _toast('Gagal: $e');
    }
  }

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: TabBar(
            controller: _tab,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: Ag.violet,
            unselectedLabelColor: Ag.dim,
            indicatorColor: Ag.violet,
            labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontSize: 11.5),
            tabs: _tabs.map((t) => Tab(text: t)).toList(),
          ),
        ),
        if (_loading)
          const LinearProgressIndicator(minHeight: 1.5, color: Ag.violet)
        else
          const Divider(height: 1, color: Ag.line),
        Expanded(
          child: _err != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Gagal memuat: $_err',
                        style: const TextStyle(color: Ag.danger, fontSize: 12)),
                  ),
                )
              : TabBarView(
                  controller: _tab,
                  children: [
                    _mcpTab(),
                    _personaTab(),
                    _memoriTab(),
                    _jadwalTab(),
                    _webhookTab(),
                    _cariTab(),
                    _statsTab(),
                    _backupTab(),
                    _vaultTab(),
                    _izinTab(),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _wrap(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: children,
      );

  Widget _empty(String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(t, style: const TextStyle(fontSize: 12, color: Ag.dimmer, height: 1.5)),
      );

  Widget _rowCard(String title, String sub, {Widget? trailing, VoidCallback? onTap}) =>
      Panel(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600, color: Ag.text)),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(sub,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, color: Ag.dim, fontFamily: Ag.mono)),
                    ),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      );

  Widget _miniBtn(String label, VoidCallback onTap, {IconData? icon}) => TextButton.icon(
        onPressed: onTap,
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 15),
        label: Text(label, style: const TextStyle(fontSize: 11.5)),
        style: TextButton.styleFrom(
          foregroundColor: Ag.violet,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );

  Widget _mcpTab() => _wrap([
        SectionLabel('Server MCP',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              _miniBtn('Cek', _cekMcp, icon: Icons.wifi_tethering_rounded),
              _miniBtn('Tambah', _tambahMcp, icon: Icons.add_rounded),
            ])),
        if (_mcp.isEmpty)
          _empty('Belum ada server MCP. Tambah server stdio (mis. npx @modelcontextprotocol/server-filesystem /root) '
              'atau server HTTP MCP. Tool-nya otomatis tersedia untuk agent sebagai mcp__<server>__<tool>.')
        else
          ..._mcp.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _rowCard(
                  '${s['name']}',
                  '${s['transport']} · ${s['enabled'] == true ? 'aktif' : 'nonaktif'}'
                  '${(s['command'] ?? '').toString().isNotEmpty ? ' · ${s['command']} ${(s['args'] ?? []).join(' ')}' : ''}',
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Ag.dimmer),
                    onPressed: () async {
                      await Api.instance.delete('/api/mcp/${s['name']}');
                      await _muat();
                    },
                  ),
                ),
              )),
      ]);

  Widget _personaTab() => _wrap([
        SectionLabel('Persona',
            trailing: _miniBtn('Baru', _tambahPersona, icon: Icons.add_rounded)),
        ..._personas.map((p) {
          final aktif = p['name'] == _personaAktif;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _rowCard(
              '${p['name']}${aktif ? '  ·  AKTIF' : ''}',
              '${p['desc'] ?? ''}',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!aktif)
                  _miniBtn('Pakai', () => _pakaiPersona('${p['name']}')),
                if (p['name'] != 'default')
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Ag.dimmer),
                    onPressed: () async {
                      await Api.instance.delete('/api/personas/${p['name']}');
                      await _muat();
                    },
                  ),
              ]),
            ),
          );
        }),
      ]);

  Widget _memoriTab() => _wrap([
        SectionLabel('Memori percakapan',
            trailing: _miniBtn('Ubah', _simpanMemori, icon: Icons.edit_outlined)),
        Panel(
          child: Text(
            (_memory['summary'] ?? '').toString().trim().isEmpty
                ? 'Belum ada ringkasan untuk percakapan ini. Memori dipakai sebagai konteks '
                    'tambahan di setiap giliran agent.'
                : _memory['summary'].toString(),
            style: const TextStyle(fontSize: 12, color: Ag.dim, height: 1.5),
          ),
        ),
      ]);

  Widget _jadwalTab() => _wrap([
        SectionLabel('Jadwal tugas (cron)',
            trailing: _miniBtn('Tambah', _tambahJadwal, icon: Icons.add_rounded)),
        if (_schedules.isEmpty)
          _empty('Belum ada jadwal. Contoh: "0 9 * * *" untuk tugas agent tiap hari jam 9.')
        else
          ..._schedules.map((j) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _rowCard(
                  '${j['name']}  ·  ${j['cron']}',
                  '${j['prompt']}',
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Ag.dimmer),
                    onPressed: () async {
                      await Api.instance.delete('/api/schedules/${j['id']}');
                      await _muat();
                    },
                  ),
                ),
              )),
      ]);

  Widget _webhookTab() => _wrap([
        SectionLabel('Webhook keluar',
            trailing: _miniBtn('Tambah', _tambahWebhook, icon: Icons.add_rounded)),
        if (_webhooks.isEmpty)
          _empty('Belum ada webhook. Myosa akan POST JSON ke URL ini saat giliran selesai, '
              'jadwal jalan, atau uji.')
        else
          ..._webhooks.map((w) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _rowCard(
                  '${w['name']}',
                  '${w['url_masked'] ?? ''} · event: ${(w['events'] ?? []).join(', ')}',
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Ag.dimmer),
                    onPressed: () async {
                      await Api.instance.delete('/api/webhooks/${w['id']}');
                      await _muat();
                    },
                  ),
                ),
              )),
      ]);

  Widget _cariTab() => _wrap([
        const SectionLabel('Pencarian riwayat penuh'),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              onSubmitted: (_) => _cari(),
              decoration: const InputDecoration(
                hintText: 'cari di semua percakapan…',
                isDense: true,
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: Ag.dimmer),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _miniBtn('Cari', _cari, icon: Icons.arrow_forward_rounded),
        ]),
        const SizedBox(height: 10),
        if (_mencari)
          const LinearProgressIndicator(minHeight: 1.5, color: Ag.violet)
        else if (_hasilCari.isEmpty)
          _empty('Ketik kata kunci lalu tekan Cari. Hasil menampilkan judul percakapan dan cuplikan yang cocok.')
        else
          ..._hasilCari.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _rowCard(
                  '${r['title']}  (${r['hit_count']} cocok)',
                  ((r['hits'] as List? ?? []).map((h) => (h as Map)['snippet'] ?? '').join('  |  ')),
                ),
              )),
      ]);

  Widget _statsTab() {
    final total = (_stats['total'] as Map?)?.cast<String, dynamic>() ?? {};
    final models = _rows(_stats['models']);
    final days = _rows(_stats['days']);
    final maxCost = days.fold<double>(
        0, (m, d) => ((d['cost'] ?? 0) as num).toDouble() > m ? ((d['cost'] ?? 0) as num).toDouble() : m);
    return _wrap([
      const SectionLabel('Statistik pemakaian & perkiraan biaya'),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatRow('Panggilan', '${total['calls'] ?? 0}'),
          StatRow('Token masuk', '${total['in'] ?? 0}'),
          StatRow('Token keluar', '${total['out'] ?? 0}'),
          StatRow('Perkiraan biaya', '\$${((total['cost'] ?? 0) as num).toStringAsFixed(4)}'),
        ]),
      ),
      const SizedBox(height: 12),
      const SectionLabel('14 hari terakhir'),
      ...days.map((d) {
        final cost = ((d['cost'] ?? 0) as num).toDouble();
        final frac = maxCost <= 0 ? 0.0 : (cost / maxCost).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            SizedBox(
                width: 86,
                child: Text('${d['day']}',
                    style: const TextStyle(fontSize: 10.5, color: Ag.dimmer, fontFamily: Ag.mono))),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: frac,
                  minHeight: 8,
                  backgroundColor: Ag.panelHi,
                  color: Ag.violet,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
                width: 58,
                child: Text('\$${cost.toStringAsFixed(3)}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 10.5, color: Ag.dim, fontFamily: Ag.mono))),
          ]),
        );
      }),
      const SizedBox(height: 12),
      const SectionLabel('Per model'),
      if (models.isEmpty)
        _empty('Belum ada data.')
      else
        ...models.map((m) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _rowCard(
                '${m['model']}',
                '${m['calls']} panggilan · in ${m['in']} · out ${m['out']} · \$${((m['cost'] ?? 0) as num).toStringAsFixed(4)}',
              ),
            )),
      const SizedBox(height: 6),
      Text('${_stats['prices_note'] ?? ''}',
          style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
    ]);
  }

  Widget _backupTab() => _wrap([
        SectionLabel('Pencadangan & restore konfigurasi',
            trailing: _miniBtn('Backup', _buatBackup, icon: Icons.save_rounded)),
        _empty('Backup menyimpan config, persona, jadwal, webhook, MCP, memori, dan vault '
            'tanpa nilai rahasia (kunci API dikosongkan).'),
        ..._backups.map((b) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _rowCard(
                '${b['file']}',
                '${b['size']} byte',
                trailing: _miniBtn('Restore', () => _restore('${b['file']}')),
              ),
            )),
      ]);

  Widget _vaultTab() => _wrap([
        SectionLabel('Vault kunci API',
            trailing: _miniBtn('Tambah', _tambahVault, icon: Icons.add_rounded)),
        _empty('Simpan kunci pihak ketiga (mis. untuk MCP env/header). Pakai \${VAULT:nama} '
            'di env/header MCP agar nilainya diisi otomatis. Nilai tidak pernah dikirim balik ke aplikasi.'),
        ..._vault.map((k) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _rowCard(
                '${k['name']}',
                '${k['value_masked']} (${k['length']} karakter)',
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Ag.dimmer),
                  onPressed: () async {
                    await Api.instance.delete('/api/vault/${k['name']}');
                    await _muat();
                  },
                ),
              ),
            )),
      ]);

  Widget _izinTab() {
    const tools = ['bash', 'write_file', 'edit_file', 'phone', 'ssh', 'shell', 'scp'];
    return _wrap([
      const SectionLabel('Izin per-tool'),
      _empty('Atur apakah tool tertentu selalu diizinkan, selalu ditolak, atau tetap bertanya. '
          'Aturan keras Myosa tetap berlaku walau tool diizinkan.'),
      ...tools.map((t) {
        final mode = (_perms[t] ?? 'ask').toString();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              Expanded(
                child: Text(t,
                    style: const TextStyle(
                        fontSize: 12.5, fontFamily: Ag.mono, color: Ag.text)),
              ),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 10.5)),
                ),
                segments: const [
                  ButtonSegment(value: 'ask', label: Text('Tanya')),
                  ButtonSegment(value: 'allow', label: Text('Izinkan')),
                  ButtonSegment(value: 'deny', label: Text('Tolak')),
                ],
                selected: {mode},
                onSelectionChanged: (v) => _setPerm(t, v.first),
              ),
            ]),
          ),
        );
      }),
    ]);
  }
}
