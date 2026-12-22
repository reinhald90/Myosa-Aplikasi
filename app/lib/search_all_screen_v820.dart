import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Pencarian Global v8.2.0 — /api/search-all.
///
/// Mencari di sesi percakapan, catatan, lampiran, dan file kerja di server.
/// Semua hasil berasal dari isi nyata (bukan indeks palsu).
class SearchAllScreen extends StatefulWidget {
  const SearchAllScreen({super.key, this.onOpenSession});

  /// Dibuka bila user mengetuk hasil dari grup "sessions".
  final ValueChanged<String>? onOpenSession;

  @override
  State<SearchAllScreen> createState() => _SearchAllScreenState();
}

class _SearchAllScreenState extends State<SearchAllScreen> {
  final _q = TextEditingController();
  bool _busy = false;
  String? _err;
  Map<String, dynamic> _res = {};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _cari() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final d = await Api.instance.get('/api/search-all', {'q': q, 'limit': '20'});
      if (!mounted) return;
      setState(() {
        _res = d;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _busy = false;
      });
    }
  }

  List<Map<String, dynamic>> _group(String k) => ((_res['groups'] as Map?)?[k] as List? ?? [])
      .map((e) => (e as Map).cast<String, dynamic>())
      .toList();

  @override
  Widget build(BuildContext context) {
    final counts = (_res['counts'] as Map?)?.cast<String, dynamic>() ?? {};
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Cari di sesi, catatan, lampiran, file…',
                  prefixIcon: Icon(Icons.search, size: 16, color: Ag.dimmer),
                ),
                onSubmitted: (_) => _cari(),
              ),
            ),
            const SizedBox(width: 8),
            SolidButton(
              label: 'Cari',
              icon: Icons.travel_explore,
              busy: _busy,
              onPressed: _busy ? null : _cari,
            ),
          ]),
        ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text('Gagal: $_err',
                style: const TextStyle(fontSize: 11.5, color: Ag.clay)),
          ),
        if (_res.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${_res['total'] ?? 0} hasil · sesi ${counts['sessions'] ?? 0} · '
                'catatan ${counts['notes'] ?? 0} · lampiran ${counts['attachments'] ?? 0} · '
                'file ${counts['files'] ?? 0}',
                key: const ValueKey('search-all-counts'),
                style: const TextStyle(fontSize: 11, color: Ag.dim),
              ),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              ..._group('sessions').map((r) => _card(
                    icon: Icons.chat_bubble_outline,
                    title: (r['title'] ?? '-').toString(),
                    subtitle: (r['snippet'] ?? '').toString(),
                    onTap: widget.onOpenSession == null
                        ? null
                        : () => widget.onOpenSession!((r['id'] ?? '').toString()),
                  )),
              ..._group('notes').map((r) => _card(
                    icon: Icons.sticky_note_2_outlined,
                    title: 'catatan',
                    subtitle: (r['line'] ?? '').toString(),
                  )),
              ..._group('attachments').map((r) => _card(
                    icon: Icons.attach_file,
                    title: (r['name'] ?? '-').toString(),
                    subtitle: '${r['mime'] ?? ''} · ${r['size'] ?? 0} byte',
                  )),
              ..._group('files').map((r) => _card(
                    icon: Icons.description_outlined,
                    title: (r['path'] ?? '-').toString(),
                    subtitle: (r['snippet'] ?? '').toString(),
                  )),
              if (_res.isEmpty && !_busy)
                const Padding(
                  padding: EdgeInsets.only(top: 30),
                  child: Center(
                    child: Text('Ketik kata kunci lalu tekan Cari.',
                        style: TextStyle(fontSize: 12, color: Ag.dimmer)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          onTap: onTap,
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 15, color: Ag.dim),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Ag.text)),
                    if (subtitle.isNotEmpty)
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Ag.dim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
