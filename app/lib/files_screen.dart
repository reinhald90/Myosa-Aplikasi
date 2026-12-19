import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'theme.dart';

/// Penjelajah file di server. Semua aksi dibatasi ke folder yang bisa dibaca
/// user backend, dan unggahan hanya dari file yang dipilih user (izin sistem).
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key, required this.getSessionId});
  final String Function() getSessionId;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  String _path = '/root';
  String? _parent;
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _buka(_path);
  }

  Future<void> _buka(String path) async {
    if (!Api.instance.cfg.isReady) {
      setState(() => _error = 'Isi alamat server & token di tab Server dulu.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await Api.instance.get('/api/files', {
        'path': path,
        'session_id': widget.getSessionId(),
      });
      setState(() {
        _path = d['path'] as String? ?? path;
        _parent = d['parent'] as String?;
        _items = (d['items'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1048576).toStringAsFixed(1)} MB';
    return '${(bytes / 1073741824).toStringAsFixed(2)} GB';
  }

  IconData _iconFor(Map<String, dynamic> it) {
    if (it['is_dir'] == true) return Icons.folder_rounded;
    final n = (it['name'] as String? ?? '').toLowerCase();
    if (n.endsWith('.png') || n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.webp')) {
      return Icons.image_rounded;
    }
    if (n.endsWith('.py') || n.endsWith('.dart') || n.endsWith('.js') || n.endsWith('.sh')) {
      return Icons.code_rounded;
    }
    if (n.endsWith('.md') || n.endsWith('.txt')) return Icons.description_rounded;
    if (n.endsWith('.zip') || n.endsWith('.gz') || n.endsWith('.xz')) return Icons.archive_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Future<void> _unggah() async {
    final res = await FilePicker.platform.pickFiles(withData: false);
    if (res == null || res.files.single.path == null) return;
    final f = res.files.single;
    setState(() => _uploading = true);
    try {
      final bytes = await File(f.path!).readAsBytes();
      final d = await Api.instance.upload(_path, f.name, bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Terunggah: ${d['path']} (${_size((d['size'] as num?)?.toInt() ?? 0)})')),
      );
      await _buka(_path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal unggah: $e')));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _unduh(Map<String, dynamic> it) async {
    try {
      final url = Api.instance.downloadUrl(it['path'] as String);
      final r = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 2));
      if (r.statusCode >= 400) throw 'HTTP ${r.statusCode}';
      final dir = await getApplicationDocumentsDirectory();
      final out = File('${dir.path}/${it['name']}');
      await out.writeAsBytes(r.bodyBytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tersimpan di ${out.path} (${_size(r.bodyBytes.length)})')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal unduh: $e')));
    }
  }

  Future<void> _lihat(Map<String, dynamic> it) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: Ag.accent)),
    );
    try {
      final d = await Api.instance.get('/api/files/read', {
        'path': it['path'] as String,
        'session_id': widget.getSessionId(),
      });
      if (!mounted) return;
      Navigator.of(context).pop();
      final content = d['content'] as String? ?? '';
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Ag.panel,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .82,
          builder: (_, sc) => Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.description_rounded, size: 17, color: Ag.sage),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        it['name'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(_size((d['size'] as num?)?.toInt() ?? 0),
                        style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Ag.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Ag.line),
                    ),
                    child: SingleChildScrollView(
                      controller: sc,
                      child: SelectableText(
                        content.isEmpty ? '(file kosong)' : content,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal baca: $e')));
    }
  }

  Future<void> _buatFolder() async {
    final c = TextEditingController();
    final nama = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Folder baru', style: TextStyle(fontSize: 16)),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'nama-folder'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Buat')),
        ],
      ),
    );
    if (nama == null || nama.trim().isEmpty) return;
    try {
      await Api.instance.post('/api/files/mkdir', {'path': nama}, {'session_id': widget.getSessionId()});
      await _buka(_path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 10, 10),
          child: Row(
            children: [
              if (_parent != null)
                IconButton(
                  onPressed: () => _buka(_parent!),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  style: IconButton.styleFrom(backgroundColor: Ag.panel, side: const BorderSide(color: Ag.line)),
                  tooltip: 'Naik satu folder',
                ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _path,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Ag.dim),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: _buatFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 17),
                color: Ag.dim,
                tooltip: 'Folder baru',
              ),
              IconButton(
                onPressed: _uploading ? null : _unggah,
                icon: _uploading
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_rounded, size: 18),
                color: Ag.sage,
                tooltip: 'Unggah file',
              ),
              IconButton(
                onPressed: () => _buka(_path),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                color: Ag.dim,
                tooltip: 'Muat ulang',
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: Ag.accent))
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center,
                            style: const TextStyle(color: Ag.danger, fontSize: 12.5, height: 1.5)),
                      ),
                    )
                  : _items.isEmpty
                      ? const Center(
                          child: Text('Folder kosong', style: TextStyle(color: Ag.dimmer, fontSize: 12.5)),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                          itemCount: _items.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: Ag.line),
                          itemBuilder: (_, i) {
                            final it = _items[i];
                            final isDir = it['is_dir'] == true;
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                              leading: Icon(
                                _iconFor(it),
                                size: 19,
                                color: isDir ? Ag.accent : Ag.dim,
                              ),
                              title: Text(
                                it['name'].toString(),
                                style: TextStyle(fontSize: 13, color: isDir ? Ag.text : Ag.dim),
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: isDir
                                  ? null
                                  : Text(
                                      _size((it['size'] as num?)?.toInt() ?? 0),
                                      style: const TextStyle(fontSize: 10.5, color: Ag.dimmer),
                                    ),
                              trailing: isDir
                                  ? const Icon(Icons.chevron_right_rounded, size: 18, color: Ag.dimmer)
                                  : IconButton(
                                      onPressed: () => _unduh(it),
                                      icon: const Icon(Icons.download_rounded, size: 17),
                                      color: Ag.dimmer,
                                      tooltip: 'Unduh',
                                    ),
                              onTap: () => isDir ? _buka(it['path'] as String) : _lihat(it),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
