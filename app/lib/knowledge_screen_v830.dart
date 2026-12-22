import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Perpustakaan Pengetahuan v8.3.0 — /api/knowledge.
///
/// Tambah dokumen (teks), lihat daftar, cari dengan skor BM25 nyata, hapus.
class KnowledgeScreen extends StatefulWidget {
  const KnowledgeScreen({super.key});

  @override
  State<KnowledgeScreen> createState() => _KnowledgeScreenState();
}

class _KnowledgeScreenState extends State<KnowledgeScreen> {
  final _q = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _err;
  String _status = '';
  List<Map<String, dynamic>> _docs = [];
  List<Map<String, dynamic>> _hits = [];
  bool _mencari = false;

  @override
  void initState() {
    super.initState();
    _muat();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  static List<Map<String, dynamic>> _rows(dynamic v) =>
      (v as List? ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _muat() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final d = await Api.instance.get('/api/knowledge');
      if (!mounted) return;
      setState(() {
        _docs = _rows(d['docs']);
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

  Future<void> _tambah() async {
    final title = TextEditingController();
    final text = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Tambah dokumen', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'Judul'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: text,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: 'Isi teks',
                alignLabelWithHint: true,
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.post('/api/knowledge',
          {'title': title.text.trim(), 'text': text.text});
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Dokumen disimpan: ${r['chunks']} potongan, ${r['chars']} karakter';
      });
      await _muat();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Gagal simpan: $e';
      });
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
      final d = await Api.instance.get('/api/knowledge/search', {'q': q, 'limit': '5'});
      if (!mounted) return;
      setState(() {
        _hits = _rows(d['results']);
        _mencari = true;
        _busy = false;
        _status = d['note']?.toString() ??
            '${d['count']} hasil dari ${d['corpus_chunks']} potongan';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _err = '$e';
      });
    }
  }

  Future<void> _hapus(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Hapus dokumen?', style: TextStyle(fontSize: 15)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.delete('/api/knowledge/$id');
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
          child: Column(children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  decoration: const InputDecoration(
                    hintText: 'Cari di perpustakaan (BM25)…',
                    prefixIcon: Icon(Icons.search, size: 16, color: Ag.dimmer),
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
                child: Text(
                  _err != null ? 'Gagal: $_err' : _status,
                  style: TextStyle(fontSize: 11, color: _err != null ? Ag.clay : Ag.dim),
                ),
              ),
              SolidButton(
                label: 'Tambah',
                icon: Icons.add,
                tone: BtnTone.ghost,
                onPressed: _busy ? null : _tambah,
              ),
            ]),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (_mencari) ...[
                const SectionLabel('hasil', icon: Icons.search),
                ..._hits.map((h) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Panel(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text((h['title'] ?? '-').toString(),
                                    style: const TextStyle(fontSize: 12)),
                              ),
                              Text('skor ${h['score']}',
                                  style: const TextStyle(
                                      fontFamily: Ag.mono, fontSize: 10, color: Ag.violet)),
                            ]),
                            const SizedBox(height: 4),
                            Text((h['text'] ?? '').toString(),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
                          ],
                        ),
                      ),
                    )),
                if (_hits.isEmpty)
                  const Text('Tidak ada hasil.',
                      style: TextStyle(fontSize: 11.5, color: Ag.dimmer)),
                const SizedBox(height: 10),
              ],
              SectionLabel('dokumen (${_docs.length})', icon: Icons.library_books_outlined),
              if (_docs.isEmpty)
                const Text('Belum ada dokumen. Ketuk "Tambah".',
                    style: TextStyle(fontSize: 12, color: Ag.dimmer)),
              ..._docs.map((d) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Panel(
                      padding: const EdgeInsets.all(10),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text((d['title'] ?? '-').toString(),
                                  style: const TextStyle(fontSize: 12)),
                              Text('${d['chunks']} potongan · ${d['chars']} karakter',
                                  style: const TextStyle(fontSize: 10.5, color: Ag.dim)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 16, color: Ag.danger),
                          onPressed: () => _hapus((d['id'] ?? '').toString()),
                          visualDensity: VisualDensity.compact,
                        ),
                      ]),
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }
}
