import 'package:flutter/material.dart';

import 'api.dart';
import 'design_tokens.dart';
import 'theme.dart';

/// Pemilih model cepat: bottom sheet berisi daftar model dari backend.
///
/// Dipakai dari header chat supaya ganti model tidak perlu masuk Pengaturan.
/// Daftar diambil dari `/api/models` (endpoint yang sudah ada) dan pilihan
/// disimpan lewat `Api.saveModel` sehingga langsung dipakai giliran berikutnya.
Future<String?> showModelPicker(BuildContext context) async {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Ag.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
    ),
    builder: (_) => const _ModelSheet(),
  );
}

class _ModelSheet extends StatefulWidget {
  const _ModelSheet();

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  List<String> _models = const [];
  String _selected = '';
  String _filter = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selected = Api.instance.model;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Api.instance.get('/api/models');
      final rows = (r['models'] as List? ?? [])
          .map((e) => (e is Map ? e['id'] : e).toString())
          .where((e) => e.isNotEmpty)
          .toList();
      if (!mounted) return;
      setState(() {
        _models = rows;
        _selected = (r['selected'] ?? _selected).toString();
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

  List<String> get _shown {
    final f = _filter.trim().toLowerCase();
    if (f.isEmpty) return _models;
    return _models.where((m) => m.toLowerCase().contains(f)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: h * .72,
          child: Column(
            children: [
              // pegangan
              Container(
                width: 34,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                decoration: BoxDecoration(
                  color: Ag.lineHi,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Text('Pilih model',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700,
                            color: Ag.text)),
                    const SizedBox(width: 8),
                    if (_loading)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 1.6, color: Ag.violet),
                      ),
                    const Spacer(),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: TextField(
                  autofocus: false,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    hintText: 'cari model…',
                    prefixIcon: Icon(Icons.search, size: 15, color: Ag.dimmer),
                    prefixIconConstraints:
                        BoxConstraints(minWidth: 32, minHeight: 32),
                  ),
                  onChanged: (v) => setState(() => _filter = v),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Gagal memuat: $_error',
                    style: const TextStyle(fontSize: 11.5, color: Ag.danger),
                  ),
                ),
              Expanded(
                child: _loading && _models.isEmpty
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Ag.violet),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount: _shown.length,
                        itemBuilder: (_, i) {
                          final m = _shown[i];
                          final on = m == _selected;
                          return Pressable(
                            onTap: () async {
                              await Api.instance.saveModel(m);
                              if (!context.mounted) return;
                              Navigator.of(context).pop(m);
                            },
                            borderRadius: Ds.brSm,
                            child: Container(
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 1),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 11),
                              decoration: BoxDecoration(
                                color: on
                                    ? Ag.violet.withOpacity(.12)
                                    : Colors.transparent,
                                borderRadius: Ds.brSm,
                                border: Border.all(
                                    color: on
                                        ? Ag.violet.withOpacity(.30)
                                        : Colors.transparent),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    on
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    size: 15,
                                    color: on ? Ag.violet : Ag.dimmer,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      m,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: Ag.mono,
                                        fontSize: 11.5,
                                        color: on ? Ag.text : Ag.dim,
                                        fontWeight: on
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
