import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Snapshot v8.2.0 — salinan data aplikasi di server (/api/snapshot).
///
/// Buat snapshot (tanpa berkas rahasia), daftar, pulihkan, atau hapus.
/// Pulihkan dan hapus selalu minta konfirmasi.
class SnapshotScreen extends StatefulWidget {
  const SnapshotScreen({super.key});

  @override
  State<SnapshotScreen> createState() => _SnapshotScreenState();
}

class _SnapshotScreenState extends State<SnapshotScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _err;
  String _status = '';
  List<Map<String, dynamic>> _rows = [];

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
    try {
      final d = await Api.instance.get('/api/snapshot');
      if (!mounted) return;
      setState(() {
        _rows = (d['snapshots'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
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

  Future<void> _buat() async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Buat snapshot', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: note,
          decoration: const InputDecoration(hintText: 'catatan (opsional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Buat')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.post('/api/snapshot', {'note': note.text.trim()});
      final s = (r['snapshot'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Snapshot ${s['name']} dibuat: ${s['files']} berkas, '
            '${s['bytes']} byte';
      });
      await _muat();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Gagal buat snapshot: $e';
      });
    }
  }

  Future<void> _pulihkan(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text('Pulihkan $name?', style: const TextStyle(fontSize: 15)),
        content: const Text('File data di ~/.myosa-app akan ditimpa oleh isi snapshot.',
            style: TextStyle(fontSize: 12.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Pulihkan')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.post('/api/snapshot/restore', {'name': name});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Dipulihkan ${r['restored'] ?? 0} berkas dari $name';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Gagal pulihkan: $e';
      });
    }
  }

  Future<void> _hapus(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text('Hapus snapshot $name?', style: const TextStyle(fontSize: 15)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.delete('/api/snapshot/$name');
      await _muat();
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal hapus: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet));
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [
            Expanded(
              child: Text(
                _err != null ? 'Gagal memuat: $_err' : _status,
                style: TextStyle(fontSize: 11.5, color: _err != null ? Ag.clay : Ag.cyan),
              ),
            ),
            SolidButton(
              label: 'Buat snapshot',
              icon: Icons.camera_alt_outlined,
              busy: _busy,
              onPressed: _busy ? null : _buat,
            ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _muat,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (_rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 30),
                    child: Center(
                      child: Text('Belum ada snapshot.',
                          style: TextStyle(fontSize: 12, color: Ag.dimmer)),
                    ),
                  ),
                ..._rows.map((s) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s['name']?.toString() ?? '-',
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            Text(
                              '${s['files'] ?? 0} berkas · ${s['bytes'] ?? 0} byte'
                              '${(s['note'] ?? '').toString().isNotEmpty ? ' · ${s['note']}' : ''}'
                              '${s['complete'] == false ? ' · tidak lengkap' : ''}',
                              style: const TextStyle(fontSize: 11, color: Ag.dim),
                            ),
                            const SizedBox(height: 8),
                            Row(children: [
                              Expanded(
                                child: SolidButton(
                                  label: 'Pulihkan',
                                  icon: Icons.restore,
                                  tone: BtnTone.ghost,
                                  onPressed: _busy
                                      ? null
                                      : () => _pulihkan(s['name'].toString()),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SolidButton(
                                  label: 'Hapus',
                                  icon: Icons.delete_outline,
                                  tone: BtnTone.danger,
                                  onPressed: _busy
                                      ? null
                                      : () => _hapus(s['name'].toString()),
                                ),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    )),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
