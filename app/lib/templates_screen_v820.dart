import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'theme.dart';

/// Template Prompt v8.2.0 — CRUD + render di backend (/api/templates).
///
/// Variabel `{{nama}}` dideteksi backend. "Salin hasil" menyalin teks
/// yang sudah dirender ke clipboard supaya bisa ditempel ke composer.
class TemplatesScreen extends StatefulWidget {
  const TemplatesScreen({super.key});

  @override
  State<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends State<TemplatesScreen> {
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
      final d = await Api.instance.get('/api/templates');
      if (!mounted) return;
      setState(() {
        _rows = (d['templates'] as List? ?? [])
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

  Future<void> _edit([Map<String, dynamic>? t]) async {
    final name = TextEditingController(text: (t?['name'] ?? '').toString());
    final cat = TextEditingController(text: (t?['category'] ?? 'umum').toString());
    final prompt = TextEditingController(text: (t?['prompt'] ?? '').toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text(t == null ? 'Template baru' : 'Edit template',
            style: const TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Nama'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: cat,
              decoration: const InputDecoration(labelText: 'Kategori'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: prompt,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Prompt (pakai {{variabel}})',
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
      await Api.instance.post('/api/templates', {
        if (t != null) 'id': t['id'],
        'name': name.text.trim(),
        'category': cat.text.trim(),
        'prompt': prompt.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Template "${name.text.trim()}" tersimpan';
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

  Future<void> _pakai(Map<String, dynamic> t) async {
    final vars = ((t['vars'] as List?) ?? []).map((e) => e.toString()).toList();
    final ctrls = {for (final v in vars) v: TextEditingController()};
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text(t['name']?.toString() ?? 'Template', style: const TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (vars.isEmpty)
              const Text('Template ini tidak punya variabel.',
                  style: TextStyle(fontSize: 12, color: Ag.dim)),
            ...vars.map((v) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: ctrls[v],
                    decoration: InputDecoration(labelText: v),
                  ),
                )),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Buat')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await Api.instance.post('/api/templates/${t['id']}/render', {
        'values': {for (final e in ctrls.entries) e.key: e.value.text},
      });
      await Clipboard.setData(ClipboardData(text: (r['text'] ?? '').toString()));
      if (!mounted) return;
      setState(() => _status = 'Teks template disalin ke clipboard');
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = 'Gagal render: $e');
    }
  }

  Future<void> _hapus(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: Text('Hapus template "${t['name']}"?', style: const TextStyle(fontSize: 15)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Api.instance.delete('/api/templates/${t['id']}');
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
              label: 'Template baru',
              icon: Icons.add,
              onPressed: _busy ? null : () => _edit(),
            ),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _muat,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: _rows.map((t) {
                final vars = ((t['vars'] as List?) ?? []).map((e) => e.toString()).toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Panel(
                    onTap: () => _pakai(t),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(t['name']?.toString() ?? '-',
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600)),
                          ),
                          Text((t['category'] ?? '').toString(),
                              style: const TextStyle(fontSize: 10, color: Ag.dim)),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 16, color: Ag.dim),
                            onPressed: () => _edit(t),
                            visualDensity: VisualDensity.compact,
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 16, color: Ag.danger),
                            onPressed: () => _hapus(t),
                            visualDensity: VisualDensity.compact,
                          ),
                        ]),
                        Text(
                          (t['prompt'] ?? '').toString(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: Ag.dim),
                        ),
                        if (vars.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: vars
                                .map((v) => Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Ag.panelHi,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text('{{$v}}',
                                          style: const TextStyle(
                                              fontFamily: Ag.mono,
                                              fontSize: 10,
                                              color: Ag.violet)),
                                    ))
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }
}
