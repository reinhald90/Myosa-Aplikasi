import 'package:flutter/material.dart';

import 'history_models.dart';
import 'theme.dart';

/// Layar riwayat percakapan: cari judul/isi, buka percakapan lama, hapus.
///
/// Semua data berasal dari backend nyata (`/api/sessions`), bukan contoh.
/// Percakapan yang punya lampiran gambar ditandai supaya mudah ditemukan.
class ChatHistoryScreen extends StatefulWidget {
  const ChatHistoryScreen({
    super.key,
    required this.onOpen,
    required this.activeSessionId,
  });

  final Future<void> Function(String id) onOpen;
  final String activeSessionId;

  @override
  State<ChatHistoryScreen> createState() => _ChatHistoryScreenState();
}

class _ChatHistoryScreenState extends State<ChatHistoryScreen> {
  final _search = TextEditingController();
  List<ChatSummary> _rows = const [];
  bool _loading = true;
  bool _onlyImages = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final rows = await HistoryApi.instance.list(query: _search.text.trim());
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  List<ChatSummary> get _visible =>
      _onlyImages ? _rows.where((r) => r.hasImage).toList() : _rows;

  Future<void> _delete(ChatSummary c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        title: const Text('Hapus percakapan?', style: TextStyle(fontSize: 14)),
        content: Text('"${c.title}" akan dihapus permanen dari server.',
            style: const TextStyle(fontSize: 12.5, color: Ag.dim)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal', style: TextStyle(color: Ag.dim))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus', style: TextStyle(color: Ag.danger))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await HistoryApi.instance.delete(c.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal hapus: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'Cari percakapan…',
                    prefixIcon: const Icon(Icons.search, size: 17, color: Ag.dimmer),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 15, color: Ag.dimmer),
                            onPressed: () {
                              _search.clear();
                              _load();
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                color: Ag.dim,
                tooltip: 'Muat ulang',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(
            children: [
              _chip('Semua (${_rows.length})', !_onlyImages,
                  () => setState(() => _onlyImages = false)),
              const SizedBox(width: 6),
              _chip(
                  'Bergambar (${_rows.where((r) => r.hasImage).length})',
                  _onlyImages,
                  () => setState(() => _onlyImages = true)),
            ],
          ),
        ),
        const Divider(color: Ag.line, height: 1),
        Expanded(child: _body(rows)),
      ],
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active ? Ag.violet.withOpacity(.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: active ? Ag.violet : Ag.line),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: active ? Ag.violet : Ag.dimmer)),
        ),
      );

  Widget _body(List<ChatSummary> rows) {
    if (_loading) {
      return const Center(
          child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet)));
    }
    if (_error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 22, color: Ag.danger),
              const SizedBox(height: 8),
              Text(_error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
              const SizedBox(height: 10),
              SolidButton(label: 'Coba lagi', tone: BtnTone.ghost, onPressed: _load),
            ],
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return Center(
        child: Text(
          _onlyImages ? 'Belum ada percakapan bergambar.' : 'Belum ada percakapan.',
          style: const TextStyle(fontSize: 12, color: Ag.dimmer),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(color: Ag.line, height: 1),
      itemBuilder: (_, i) {
        final c = rows[i];
        final active = c.id == widget.activeSessionId;
        return InkWell(
          onTap: () async {
            await widget.onOpen(c.id);
          },
          onLongPress: () => _delete(c),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              border: Border(
                  left: BorderSide(
                      color: active ? Ag.violet : Colors.transparent, width: 2)),
              color: active ? Ag.panel : Colors.transparent,
            ),
            child: Row(
              children: [
                Icon(c.hasImage ? Icons.image_outlined : Icons.chat_bubble_outline,
                    size: 15, color: active ? Ag.violet : Ag.dimmer),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                              color: active ? Ag.text : Ag.text)),
                      if (c.preview.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(c.preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(c.when,
                        style: const TextStyle(
                            fontFamily: Ag.mono, fontSize: 8.5, color: Ag.dimmer)),
                    Text('${c.messages} pesan',
                        style: const TextStyle(
                            fontFamily: Ag.mono, fontSize: 8.5, color: Ag.dimmer)),
                  ],
                ),
                IconButton(
                  onPressed: () => _delete(c),
                  icon: const Icon(Icons.delete_outline, size: 15),
                  color: Ag.dimmer,
                  tooltip: 'Hapus',
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
