import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'design_tokens.dart';
import 'theme.dart';

/// Lembar GitHub: info repo, PR terbuka, daftar berkas, dan tautan cepat.
///
/// Semua data lewat backend (`/api/github`) supaya token GitHub tidak pernah
/// disimpan di aplikasi.
class GithubSheet extends StatefulWidget {
  const GithubSheet({super.key});

  @override
  State<GithubSheet> createState() => _GithubSheetState();
}

class _GithubSheetState extends State<GithubSheet> {
  Map<String, dynamic>? _info;
  List<dynamic> _prs = const [];
  List<dynamic> _files = const [];
  String _path = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await Api.instance.get('/api/github');
      final prs = await Api.instance.get('/api/github/prs');
      final files = await Api.instance
          .get('/api/github/files', _path.isEmpty ? null : {'path': _path});
      if (!mounted) return;
      setState(() {
        _info = info;
        _prs = (prs['prs'] as List? ?? const []);
        _files = (files['files'] as List? ?? const []);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _open(String path) async {
    if (path.isEmpty) {
      setState(() => _path = '');
      await _load();
      return;
    }
    setState(() => _path = path);
    await _load();
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tersalin ke clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final repo = (_info?['repo'] ?? '-').toString();
    final branch = (_info?['default_branch'] ?? '-').toString();
    final private = _info?['private'] == true;

    return SafeArea(
      child: SizedBox(
        height: h * .78,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              decoration: BoxDecoration(
                color: Ag.lineHi,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 10, 6),
              child: Row(
                children: [
                  const Icon(Icons.hub_outlined, size: 16, color: Ag.violet),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      repo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Ag.text),
                    ),
                  ),
                  if (private)
                    const StatusPill(
                        label: 'privat', color: Ag.clay, compact: true),
                  const SizedBox(width: 6),
                  StatusPill(label: branch, color: Ag.sage, compact: true),
                  Pressable(
                    onTap: _load,
                    borderRadius: Ds.brSm,
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.refresh_rounded,
                          size: 17, color: Ag.dim),
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(_error!,
                    style: const TextStyle(fontSize: 11.5, color: Ag.danger)),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Ag.violet),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                children: [
                  _section('PR terbuka', '${_prs.length}'),
                  if (_prs.isEmpty) _EmptyLine('Tidak ada pull request terbuka')
                  else
                    for (final pr in _prs.take(8))
                      _row(
                        icon: Icons.call_merge_rounded,
                        title: '#${pr['number']} ${pr['title']}',
                        subtitle: '${pr['head']} → ${pr['base']}'
                            '${pr['draft'] == true ? ' · draft' : ''}',
                        onTap: () => _copy((pr['url'] ?? '').toString()),
                      ),
                  const SizedBox(height: 6),
                  _section('Berkas', _path.isEmpty ? '/' : _path),
                  if (_path.isNotEmpty)
                    _row(
                      icon: Icons.arrow_upward_rounded,
                      title: '.. (naik satu folder)',
                      subtitle: 'kembali',
                      onTap: () {
                        final bagian = _path.split('/')..removeLast();
                        _open(bagian.join('/'));
                      },
                    ),
                  if (_files.isEmpty) _EmptyLine('Folder kosong')
                  else
                    for (final f in _files)
                      _row(
                        icon: f['type'] == 'dir'
                            ? Icons.folder_outlined
                            : Icons.description_outlined,
                        title: f['name'].toString(),
                        subtitle: f['type'] == 'dir'
                            ? 'folder'
                            : '${f['size'] ?? 0} byte',
                        onTap: f['type'] == 'dir'
                            ? () => _open((f['path'] ?? '').toString())
                            : () => _copy((f['path'] ?? '').toString()),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, String count) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
        child: Row(
          children: [
            Text(title.toUpperCase(),
                style: const TextStyle(
                    fontSize: 9.5,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w600,
                    color: Ag.dimmer)),
            const SizedBox(width: 8),
            const Expanded(child: Divider(color: Ag.line, height: 1)),
            const SizedBox(width: 8),
            Text(count,
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 9, color: Ag.dimmer)),
          ],
        ),
      );

  // ignore: non_constant_identifier_names
  Widget _EmptyLine(String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
      );

  Widget _row({
    required IconData icon,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return Pressable(
      onTap: onTap,
      borderRadius: Ds.brSm,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 1),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 15, color: Ag.dim),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Ag.text)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 9.5,
                          color: Ag.dimmer)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 14, color: Ag.dimmer),
          ],
        ),
      ),
    );
  }
}

/// Helper untuk mengubah respons menjadi teks ringkas (dipakai tes).
String githubSummary(Map<String, dynamic> info) {
  final buf = StringBuffer();
  buf.writeln('repo: ${info['repo']}');
  buf.writeln('branch: ${info['default_branch']}');
  buf.writeln('privat: ${info['private']}');
  return jsonEncode(info);
}
