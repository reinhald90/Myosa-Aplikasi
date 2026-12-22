import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Bandingkan Model v8.3.0 — /api/compare.
///
/// Satu prompt dikirim paralel ke beberapa model; hasil menampilkan jawaban,
/// waktu (ms), dan galat nyata per model (tidak ada pemenang yang dikarang).
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key});

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final _prompt = TextEditingController();
  final _models = TextEditingController();
  bool _busy = false;
  String? _err;
  String _status = '';
  List<Map<String, dynamic>> _results = [];

  @override
  void initState() {
    super.initState();
    _isiModel();
  }

  @override
  void dispose() {
    _prompt.dispose();
    _models.dispose();
    super.dispose();
  }

  Future<void> _isiModel() async {
    try {
      final d = await Api.instance.get('/api/provider');
      final m = (d['model'] ?? '').toString();
      if (m.isNotEmpty && _models.text.isEmpty) {
        _models.text = m;
      }
    } catch (_) {
      // biarkan; user bisa mengetik model sendiri
    }
  }

  Future<void> _bandingkan() async {
    final p = _prompt.text.trim();
    final ms = _models.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (p.isEmpty || ms.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
      _status = 'Mengirim ke ${ms.length} model…';
    });
    try {
      final d = await Api.instance.post('/api/compare', {'prompt': p, 'models': ms});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _results = (d['results'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        _status = (d['note'] ?? '').toString();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          controller: _prompt,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Pertanyaan untuk semua model…',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _models,
          decoration: const InputDecoration(
            hintText: 'model dipisah koma (maks 4), mis. gpt-4o-mini, gemini-2.5-flash',
            prefixIcon: Icon(Icons.memory, size: 16, color: Ag.dimmer),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Text(
              _err != null ? 'Gagal: $_err' : _status,
              key: const ValueKey('compare-status'),
              style: TextStyle(fontSize: 11, color: _err != null ? Ag.clay : Ag.dim),
            ),
          ),
          SolidButton(
            label: 'Bandingkan',
            icon: Icons.compare_arrows,
            busy: _busy,
            onPressed: _busy ? null : _bandingkan,
          ),
        ]),
        const SizedBox(height: 10),
        ..._results.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text((r['model'] ?? '-').toString(),
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
                      Icon(
                        r['ok'] == true ? Icons.check_circle_outline : Icons.error_outline,
                        size: 14,
                        color: r['ok'] == true ? Ag.sage : Ag.danger,
                      ),
                      const SizedBox(width: 6),
                      Text('${r['elapsed_ms'] ?? 0} ms · ${r['chars'] ?? 0} kar',
                          style: const TextStyle(
                              fontFamily: Ag.mono, fontSize: 10, color: Ag.dim)),
                    ]),
                    const SizedBox(height: 6),
                    SelectableText(
                      r['ok'] == true
                          ? (r['text'] ?? '').toString()
                          : 'GAGAL: ${r['error'] ?? '-'}',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: r['ok'] == true ? Ag.text : Ag.clay,
                      ),
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}
