import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'theme.dart';

/// Browser Web v8.2.0 — pencarian & baca halaman dengan Chromium di server.
///
/// Endpoint: /api/webbrowse (search atau url) + /api/webbrowse/status.
/// Hasil nyata dari browser (mesin yahoo/bing/marginalia, teks halaman
/// yang sudah dirender JavaScript).
class WebBrowseScreen extends StatefulWidget {
  const WebBrowseScreen({super.key});

  @override
  State<WebBrowseScreen> createState() => _WebBrowseScreenState();
}

class _WebBrowseScreenState extends State<WebBrowseScreen> {
  final _q = TextEditingController();
  final _url = TextEditingController();
  bool _busy = false;
  String? _err;
  String _status = '';
  Map<String, dynamic> _d = {};
  bool _pageMode = false;

  @override
  void initState() {
    super.initState();
    _statusBrowser();
  }

  @override
  void dispose() {
    _q.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _statusBrowser() async {
    try {
      final s = await Api.instance.get('/api/webbrowse/status');
      final av = (s['available'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _status = av['ok'] == true
            ? 'Chromium siap · ${av['engine']}'
            : 'Browser tidak tersedia: ${av['reason'] ?? '-'}';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Status browser: $e');
    }
  }

  Future<void> _cari() async {
    final q = _q.text.trim();
    if (q.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final d = await Api.instance.post('/api/webbrowse', {'query': q, 'n': 5, 'fetch_top': 2});
      if (!mounted) return;
      setState(() {
        _d = d;
        _pageMode = false;
        _busy = false;
        _status = 'mesin ${d['engine'] ?? '-'} · ${d['count'] ?? 0} hasil · '
            '${d['elapsed'] ?? '-'}s';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _busy = false;
      });
    }
  }

  Future<void> _buka(String url) async {
    final u = url.trim();
    if (u.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final d = await Api.instance.post('/api/webbrowse', {'url': u});
      if (!mounted) return;
      setState(() {
        _d = d;
        _pageMode = true;
        _busy = false;
        _status = '${d['title'] ?? ''} · ${d['words'] ?? 0} kata · ${d['elapsed'] ?? '-'}s';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = (_d['results'] as List? ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  decoration: const InputDecoration(
                    hintText: 'Cari di web (Chromium)…',
                    prefixIcon: Icon(Icons.travel_explore, size: 16, color: Ag.dimmer),
                  ),
                  onSubmitted: (_) => _cari(),
                ),
              ),
              const SizedBox(width: 8),
              SolidButton(label: 'Cari', busy: _busy, onPressed: _busy ? null : _cari),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _url,
                  decoration: const InputDecoration(
                    hintText: 'atau buka URL (butuh render JS)…',
                    prefixIcon: Icon(Icons.link, size: 16, color: Ag.dimmer),
                  ),
                  onSubmitted: (v) => _buka(v),
                ),
              ),
              const SizedBox(width: 8),
              SolidButton(
                label: 'Buka',
                icon: Icons.open_in_new,
                tone: BtnTone.ghost,
                onPressed: _busy ? null : () => _buka(_url.text),
              ),
            ]),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _err != null ? 'Gagal: $_err' : _status,
                key: const ValueKey('webbrowse-status'),
                style: TextStyle(fontSize: 11, color: _err != null ? Ag.clay : Ag.dim),
              ),
            ),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: _pageMode
                ? [_pageCard()]
                : results.map((r) => _resultCard(r)).toList(),
          ),
        ),
      ],
    );
  }

  Widget _pageCard() => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text((_d['title'] ?? '').toString(),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            InkWell(
              onTap: () => launchUrl(Uri.parse((_d['url'] ?? '').toString()),
                  mode: LaunchMode.externalApplication),
              child: Text((_d['url'] ?? '').toString(),
                  style: const TextStyle(fontSize: 11, color: Ag.cyan)),
            ),
            const Divider(color: Ag.line, height: 18),
            SelectableText((_d['text'] ?? '').toString(),
                style: const TextStyle(fontSize: 12, height: 1.45, color: Ag.text)),
          ],
        ),
      );

  Widget _resultCard(Map<String, dynamic> r) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Ag.panelHi,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text('[${r['index']}]',
                      style: const TextStyle(
                          fontFamily: Ag.mono, fontSize: 10, color: Ag.violet)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text((r['title'] ?? '').toString(),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),
              ]),
              const SizedBox(height: 2),
              InkWell(
                onTap: () => _buka((r['url'] ?? '').toString()),
                child: Text((r['url'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10.5, color: Ag.cyan)),
              ),
              if (((r['snippet'] ?? '') as String).isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(r['snippet'].toString(),
                    style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
              ],
              if (((r['content'] ?? '') as String).isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(r['content'].toString(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
              ],
            ],
          ),
        ),
      );
}
