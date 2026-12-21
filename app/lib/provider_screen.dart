import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Pengaturan provider AI: base URL OpenAI-compatible, API key, dan model.
/// Semua disimpan di backend, jadi pindah VPS cukup ganti alamat server.
class ProviderScreen extends StatefulWidget {
  const ProviderScreen({super.key, required this.onModelChanged});
  final VoidCallback onModelChanged;

  @override
  State<ProviderScreen> createState() => _ProviderScreenState();
}

class _ProviderScreenState extends State<ProviderScreen> {
  final _name = TextEditingController();
  final _base = TextEditingController();
  final _key = TextEditingController();
  final _modelSearch = TextEditingController();

  List<String> _models = [];
  // Hasil cek hidup/mati per model: nama -> {ok, status, latency_ms, error}
  final Map<String, Map<String, dynamic>> _health = {};
  bool _checking = false;
  String _healthInfo = '';
  String _selected = '';
  String _masked = '';
  bool _hasKey = false;
  bool _loading = false;
  bool _saving = false;
  String? _msg;
  bool _msgOk = true;

  // v3.0.0: preset dari backend (/api/provider/presets) mencakup Anthropic,
  // Gemini, OpenAI, OpenRouter, Groq, DeepSeek, Together, xAI, Mistral, Ollama.
  List<Map<String, dynamic>> _presets = [];
  String _kind = 'auto';

  @override
  void initState() {
    super.initState();
    _name.text = Api.instance.providerName;
    _base.text = Api.instance.providerBase;
    _selected = Api.instance.model;
    _muat();
  }

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _key.dispose();
    _modelSearch.dispose();
    super.dispose();
  }

  Future<void> _muatPresets() async {
    try {
      final d = await Api.instance.get('/api/provider/presets');
      if (!mounted) return;
      setState(() {
        _presets = (d['presets'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
      });
    } catch (_) {
      // tetap jalan dengan preset kosong bila backend lama
    }
  }

  Future<void> _muat() async {
    if (!Api.instance.cfg.isReady) return;
    await _muatPresets();
    try {
      final d = await Api.instance.get('/api/provider');
      setState(() {
        _name.text = (d['name'] ?? '') as String;
        _base.text = (d['base_url'] ?? '') as String;
        _selected = (d['model'] ?? '') as String;
        _masked = (d['api_key_masked'] ?? '') as String;
        _hasKey = d['has_key'] == true;
        _kind = (d['kind'] ?? 'auto').toString();
        if (_kind.isEmpty) _kind = 'auto';
      });
      if (_base.text.isNotEmpty) await _saveProviderLabel();
    } catch (e) {
      setState(() {
        _msg = 'Gagal memuat pengaturan: $e';
        _msgOk = false;
      });
    }
  }

  Future<void> _saveProviderLabel() async {
    await Api.instance.saveProviderLabel(_name.text.trim(), _base.text.trim());
  }

  Future<void> _simpan({bool showToast = true}) async {
    if (!Api.instance.cfg.isReady) {
      setState(() {
        _msg = 'Isi dulu alamat server & token di tab Server.';
        _msgOk = false;
      });
      return;
    }
    setState(() => _saving = true);
    try {
      await Api.instance.put('/api/provider', {
        'name': _name.text.trim(),
        'base_url': _base.text.trim(),
        'kind': _kind,
        if (_key.text.trim().isNotEmpty) 'api_key': _key.text.trim(),
        'model': _selected,
      });
      _key.clear();
      await _saveProviderLabel();
      await _muat();
      if (showToast) {
        setState(() {
          _msg = 'Provider disimpan.';
          _msgOk = true;
        });
      }
    } catch (e) {
      setState(() {
        _msg = 'Gagal menyimpan: $e';
        _msgOk = false;
      });
    } finally {
      setState(() => _saving = false);
    }
  }

  Future<void> _ambilModel() async {
    if (_base.text.trim().isEmpty) {
      setState(() {
        _msg = 'Isi Base URL provider dulu.';
        _msgOk = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _msg = null;
    });
    try {
      // Simpan provider dulu supaya backend memakai kredensial terbaru.
      await _simpan(showToast: false);
      final d = await Api.instance.post('/api/models', {});
      final list = (d['models'] as List? ?? [])
          .map((e) => (e as Map)['id'].toString())
          .where((e) => e.isNotEmpty)
          .toList()
        ..sort();
      setState(() {
        _models = list;
        _msg = list.isEmpty
            ? 'Provider tidak mengembalikan model.'
            : '${list.length} model ditemukan.';
        _msgOk = list.isNotEmpty;
      });
    } catch (e) {
      setState(() {
        _msg = 'Gagal ambil model: $e';
        _msgOk = false;
      });
    } finally {
      setState(() => _loading = false);
    }
  }

  /// Cek model hidup/mati lewat backend: POST /api/models/health.
  Future<void> _cekModel({List<String>? only}) async {
    final target = only ?? _models;
    if (target.isEmpty) {
      setState(() {
        _msg = 'Ambil daftar model dulu sebelum cek.';
        _msgOk = false;
      });
      return;
    }
    setState(() {
      _checking = true;
      _healthInfo = 'Mengecek ${target.length} model…';
    });
    try {
      await _simpan(showToast: false);
      final d = await Api.instance.post('/api/models/health', {
        'models': target,
        'timeout': 20,
      });
      final rows = (d['results'] as List? ?? []);
      if (!mounted) return;
      setState(() {
        for (final e in rows) {
          final m = (e as Map).cast<String, dynamic>();
          _health['${m['model']}'] = m;
        }
        _healthInfo = 'Hidup ${d['alive']} · Mati ${d['dead']} · total ${d['count']}';
      });
    } catch (e) {
      setState(() {
        _msg = 'Gagal cek model: $e';
        _msgOk = false;
        _healthInfo = '';
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  /// Lencana kecil status hidup/mati + latensi untuk satu model.
  Widget _healthBadge(String model) {
    final h = _health[model];
    if (h == null) return const SizedBox.shrink();
    final ok = h['ok'] == true;
    final ms = h['latency_ms'] ?? 0;
    final color = ok ? Ag.sage : Ag.danger;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Container(
        key: ValueKey('health-${ok ? 'alive' : 'dead'}-$model'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withOpacity(.16),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withOpacity(.5)),
        ),
        child: Text(ok ? 'HIDUP ${ms}ms' : 'MATI ${h['status'] ?? 0}',
            style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                fontFamily: Ag.mono,
                color: color)),
      ),
    );
  }

  Future<void> _hapusKey() async {
    try {
      await Api.instance.put('/api/provider', {'api_key': 'hapus:'});
      await _muat();
      setState(() {
        _msg = 'API key dihapus dari server.';
        _msgOk = true;
      });
    } catch (e) {
      setState(() {
        _msg = 'Gagal: $e';
        _msgOk = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _models
        .where((m) => _modelSearch.text.trim().isEmpty
            ? true
            : m.toLowerCase().contains(_modelSearch.text.trim().toLowerCase()))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('provider'),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama provider', hintText: 'OpenRouter'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _base,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Base URL (OpenAI-compatible)',
                  hintText: 'https://openrouter.ai/api/v1',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: _presets
                    .map((p) => ActionChip(
                          label: Text('${p['name']}',
                              style: const TextStyle(fontSize: 11.5)),
                          backgroundColor: Ag.panelHi,
                          side: const BorderSide(color: Ag.line),
                          labelStyle: const TextStyle(color: Ag.dim),
                          onPressed: () {
                            setState(() {
                              _name.text = '${p['name']}';
                              final base = '${p['base_url'] ?? ''}';
                              if (base.isNotEmpty) _base.text = base;
                              _kind = '${p['kind'] ?? 'openai'}';
                              final model = '${p['model'] ?? ''}';
                              if (model.isNotEmpty && _selected.isEmpty) _selected = model;
                            });
                          },
                        ))
                    .toList(),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _key,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API key',
                  hintText: _hasKey ? 'Tersimpan: $_masked (kosongkan bila tak diubah)' : 'sk-…',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: _kind == 'auto' ? 'auto' : _kind,
                decoration: const InputDecoration(labelText: 'Jenis provider (kind)'),
                items: const [
                  DropdownMenuItem(value: 'auto', child: Text('Otomatis (deteksi dari URL/model)')),
                  DropdownMenuItem(value: 'anthropic', child: Text('Anthropic (Claude)')),
                  DropdownMenuItem(value: 'gemini', child: Text('Google Gemini')),
                  DropdownMenuItem(value: 'openai', child: Text('OpenAI-compatible (chat/completions)')),
                  DropdownMenuItem(value: 'responses', child: Text('OpenAI Responses API (/v1/responses)')),
                ],
                onChanged: (v) => setState(() => _kind = v ?? 'auto'),
              ),
              if (_hasKey)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline_rounded, size: 13, color: Ag.sage),
                      const SizedBox(width: 6),
                      const Text('Key tersimpan di server (tidak dikirim balik ke app)',
                          style: TextStyle(fontSize: 11, color: Ag.dim)),
                      const Spacer(),
                      TextButton(
                        onPressed: _hapusKey,
                        style: TextButton.styleFrom(
                          foregroundColor: Ag.danger,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                        ),
                        child: const Text('Hapus', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Ambil model',
                      icon: Icons.cloud_download_outlined,
                      busy: _loading,
                      onPressed: _ambilModel,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => _simpan(),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Ag.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                      child: const Text('Simpan', style: TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('cek-model-btn'),
                      onPressed: _checking ? null : () => _cekModel(),
                      icon: _checking
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: Ag.violet))
                          : const Icon(Icons.monitor_heart_outlined, size: 16),
                      label: Text(_checking ? 'Mengecek model…' : 'Cek model hidup/mati',
                          style: const TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Ag.violet,
                        side: const BorderSide(color: Ag.line),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6)),
                        minimumSize: const Size(0, 42),
                      ),
                    ),
                  ),
                ],
              ),
              if (_healthInfo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_healthInfo,
                      key: const ValueKey('health-info'),
                      style: const TextStyle(fontSize: 11, color: Ag.dim)),
                ),
              if (_msg != null) ...[
                const SizedBox(height: 10),
                Text(
                  _msg!,
                  style: TextStyle(fontSize: 11.5, color: _msgOk ? Ag.sage : Ag.danger, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('model', trailing: Text('${_models.length} tersedia',
                  style: const TextStyle(fontSize: 10.5, color: Ag.dimmer))),
              if (_selected.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Ag.panelHi,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Ag.accent.withOpacity(.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.bolt_rounded, size: 16, color: Ag.sage),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_selected,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                      const Text('aktif', style: TextStyle(fontSize: 10.5, color: Ag.dim)),
                    ],
                  ),
                ),
              if (_models.isNotEmpty) ...[
                TextField(
                  controller: _modelSearch,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Cari model…',
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: Ag.dimmer),
                  ),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final m = filtered[i];
                      final aktif = m == _selected;
                      return InkWell(
                        onLongPress: () => _cekModel(only: [m]),
                        onTap: () async {
                          setState(() => _selected = m);
                          await _simpan(showToast: false);
                          await Api.instance.saveModel(m);
                          widget.onModelChanged();
                          setState(() {
                            _msg = 'Model aktif: $m';
                            _msgOk = true;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          margin: const EdgeInsets.only(bottom: 5),
                          decoration: BoxDecoration(
                            color: aktif ? Ag.accent.withOpacity(.14) : Ag.bgRaised,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: aktif ? Ag.accent.withOpacity(.5) : Ag.line),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: aktif ? Ag.text : Ag.dim,
                                  ),
                                ),
                              ),
                              _healthBadge(m),
                              if (aktif) const Icon(Icons.check_rounded, size: 15, color: Ag.sage),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ] else
                const Text(
                  'Tekan "Ambil model" untuk memuat daftar model dari provider yang kamu isi.',
                  style: TextStyle(fontSize: 12, color: Ag.dimmer, height: 1.5),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
