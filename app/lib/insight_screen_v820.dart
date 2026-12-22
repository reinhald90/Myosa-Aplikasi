import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Insight v8.2.0 — ringkasan pemakaian NYATA dari backend.
///
/// Semua angka berasal dari /api/insight (agregasi usage.json, sesi,
/// lampiran, tugas, dan ukuran penyimpanan yang diukur server).
class InsightScreen extends StatefulWidget {
  const InsightScreen({super.key});

  @override
  State<InsightScreen> createState() => _InsightScreenState();
}

class _InsightScreenState extends State<InsightScreen> {
  bool _loading = true;
  String? _err;
  Map<String, dynamic> _d = {};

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
      final d = await Api.instance.get('/api/insight');
      if (!mounted) return;
      setState(() {
        _d = d;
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

  String _num(num? n) {
    final v = (n ?? 0).toDouble();
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(2)}M';
    if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}k';
    return v.toInt().toString();
  }

  String _size(num? b) {
    final v = (b ?? 0).toDouble();
    if (v >= 1024 * 1024 * 1024) return '${(v / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    if (v >= 1024 * 1024) return '${(v / (1024 * 1024)).toStringAsFixed(2)} MB';
    if (v >= 1024) return '${(v / 1024).toStringAsFixed(1)} KB';
    return '${v.toInt()} B';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet));
    }
    if (_err != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Gagal memuat insight: $_err',
                  style: const TextStyle(fontSize: 12, color: Ag.clay)),
              const SizedBox(height: 10),
              SolidButton(label: 'Coba lagi', icon: Icons.refresh, onPressed: _muat),
            ],
          ),
        ),
      );
    }
    final usage = (_d['usage'] as Map?)?.cast<String, dynamic>() ?? {};
    final total = (usage['total'] as Map?)?.cast<String, dynamic>() ?? {};
    final today = (usage['today'] as Map?)?.cast<String, dynamic>() ?? {};
    final days = (usage['days'] as List? ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final models = (usage['models'] as List? ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    final storage = (_d['storage'] as Map?)?.cast<String, dynamic>() ?? {};
    final att = (_d['attachments'] as Map?)?.cast<String, dynamic>() ?? {};
    final tasks = (_d['tasks'] as Map?)?.cast<String, dynamic>() ?? {};
    final maxCost = days.fold<double>(
        0, (m, d) => ((d['cost'] as num?)?.toDouble() ?? 0) > m ? (d['cost'] as num).toDouble() : m);

    return RefreshIndicator(
      onRefresh: _muat,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('pemakaian hari ini', icon: Icons.today_outlined),
                Text('${today['calls'] ?? 0} panggilan · \$${(today['cost'] ?? 0).toStringAsFixed(4)}',
                    key: const ValueKey('insight-today'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('masuk ${_num(today['in'] as num?)} token · keluar ${_num(today['out'] as num?)} token',
                    style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionLabel('total sepanjang waktu', icon: Icons.all_inclusive),
                StatRow('Panggilan', '${total['calls'] ?? 0}'),
                StatRow('Token masuk', _num(total['in'] as num?)),
                StatRow('Token keluar', _num(total['out'] as num?)),
                StatRow('Biaya', '\$${(total['cost'] ?? 0).toStringAsFixed(4)}'),
                const Divider(color: Ag.line, height: 18),
                StatRow('Sesi', '${_d['sessions'] ?? 0}'),
                StatRow('Pesan', '${_d['messages'] ?? 0}'),
                StatRow('Lampiran', '${att['count'] ?? 0} · ${_size(att['bytes'] as num?)}'),
                StatRow('Penyimpanan', _size(storage['total_bytes'] as num?)),
                StatRow('Tugas', '${tasks['total'] ?? tasks['count'] ?? 0}'),
                StatRow('Template', '${_d['templates'] ?? 0}'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (days.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel('biaya 14 hari terakhir', icon: Icons.bar_chart),
                  const SizedBox(height: 4),
                  ...days.reversed.map((d) {
                    final c = (d['cost'] as num?)?.toDouble() ?? 0;
                    final frac = maxCost > 0 ? (c / maxCost).clamp(0.02, 1.0) : 0.02;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 78,
                            child: Text('${d['date'] ?? '-'}',
                                style: const TextStyle(
                                    fontFamily: Ag.mono, fontSize: 10, color: Ag.dim)),
                          ),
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
                            width: 92,
                            child: Text(
                                '\$${c.toStringAsFixed(3)} · ${d['calls'] ?? 0}x',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                    fontFamily: Ag.mono, fontSize: 10, color: Ag.dim)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          const SizedBox(height: 10),
          if (models.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionLabel('per model', icon: Icons.memory),
                  ...models.map((m) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((m['model'] ?? '-').toString(),
                                style: const TextStyle(fontSize: 12, color: Ag.text)),
                            Text(
                                '${m['calls'] ?? 0} panggilan · '
                                'masuk ${_num(m['in'] as num?)} · '
                                'keluar ${_num(m['out'] as num?)} · '
                                '\$${(m['cost'] ?? 0).toStringAsFixed(4)}',
                                style: const TextStyle(fontSize: 10.5, color: Ag.dim)),
                          ],
                        ),
                      )),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
