import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Deep Research v8.3.0 — /api/research.
///
/// Mulai riset mendalam (latar belakang), pantau status nyata tiap langkah,
/// lalu baca laporan Markdown + daftar sumber (sitasi [n]).
class ResearchScreen extends StatefulWidget {
  const ResearchScreen({super.key});

  @override
  State<ResearchScreen> createState() => _ResearchScreenState();
}

class _ResearchScreenState extends State<ResearchScreen> {
  final _q = TextEditingController();
  bool _busy = false;
  String? _err;
  String _status = '';
  Map<String, dynamic> _job = {};
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _muatDaftar();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _muatDaftar() async {
    try {
      final d = await Api.instance.get('/api/research');
      if (!mounted) return;
      setState(() => _items = _rows(d['items']));
    } catch (e) {
      if (mounted) setState(() => _err = '$e');
    }
  }

  static List<Map<String, dynamic>> _rows(dynamic v) =>
      (v as List? ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _mulai() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
      _status = 'Memulai riset…';
    });
    try {
      final r = await Api.instance.post('/api/research', {'query': q});
      final id = (r['id'] ?? '').toString();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Riset $id berjalan…';
      });
      await _pantau(id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = '$e';
      });
    }
  }

  Future<void> _pantau(String id) async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(seconds: 4));
      if (!mounted) return;
      try {
        final d = await Api.instance.get('/api/research/$id');
        if (!mounted) return;
        setState(() {
          _job = d;
          _status = 'status: ${d['status']} · ${(d['steps'] as List? ?? []).length} langkah';
        });
        if (d['status'] == 'done' || d['status'] == 'failed') break;
      } catch (e) {
        if (mounted) setState(() => _err = '$e');
        break;
      }
    }
    await _muatDaftar();
  }

  @override
  Widget build(BuildContext context) {
    final sources = _rows(_job['sources']);
    final steps = _rows(_job['steps']);
    final report = (_job['report'] ?? '').toString();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              decoration: const InputDecoration(
                hintText: 'Topik riset, mis. "cara kerja fotosintesis"',
                prefixIcon: Icon(Icons.science_outlined, size: 16, color: Ag.dimmer),
              ),
              onSubmitted: (_) => _mulai(),
            ),
          ),
          const SizedBox(width: 8),
          SolidButton(label: 'Riset', busy: _busy, onPressed: _busy ? null : _mulai),
        ]),
        const SizedBox(height: 6),
        Text(
          _err != null ? 'Gagal: $_err' : _status,
          key: const ValueKey('research-status'),
          style: TextStyle(fontSize: 11, color: _err != null ? Ag.clay : Ag.dim),
        ),
        const SizedBox(height: 10),
        if (_job.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('langkah riset', icon: Icons.timeline),
                ...steps.map((s) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '• ${s['step']}: ${s['detail']}',
                        style: const TextStyle(fontSize: 11, color: Ag.dim),
                      ),
                    )),
                if (sources.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const SectionLabel('sumber', icon: Icons.link),
                  ...sources.map((s) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '[${s['index']}] ${s['title']}\n${s['url']}',
                          style: const TextStyle(fontSize: 11, color: Ag.cyan),
                        ),
                      )),
                ],
              ],
            ),
          ),
        if (report.isNotEmpty) ...[
          const SizedBox(height: 10),
          Panel(
            child: SelectableText(
              report,
              key: const ValueKey('research-report'),
              style: const TextStyle(fontSize: 12, height: 1.45, color: Ag.text),
            ),
          ),
        ],
        const SizedBox(height: 10),
        const SectionLabel('riwayat riset', icon: Icons.history),
        ..._items.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                onTap: () => _pantau((r['id'] ?? '').toString()),
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Expanded(
                    child: Text((r['query'] ?? '-').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                  ),
                  Text('${r['status']} · ${r['sources']} sumber',
                      style: const TextStyle(fontSize: 10.5, color: Ag.dim)),
                ]),
              ),
            )),
      ],
    );
  }
}
