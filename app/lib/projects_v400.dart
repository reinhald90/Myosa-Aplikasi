import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Projects (ala ChatGPT Projects): folder percakapan dengan instruksi bersama.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, this.onOpenSession});
  final void Function(String id)? onOpenSession;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  bool _loading = true;
  String? _err;
  List<Map<String, dynamic>> _projects = [];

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
      final d = await Api.instance.get('/api/projects');
      if (!mounted) return;
      setState(() {
        _projects = (d['projects'] as List? ?? [])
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

  Future<void> _buat() async {
    final name = TextEditingController();
    final desc = TextEditingController();
    final instr = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Project baru', style: TextStyle(fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama')),
            const SizedBox(height: 8),
            TextField(controller: desc, decoration: const InputDecoration(labelText: 'Deskripsi')),
            const SizedBox(height: 8),
            TextField(
                controller: instr,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Instruksi bersama (system prompt)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.instance.post('/api/projects', {
          'name': name.text.trim(),
          'desc': desc.text.trim(),
          'instructions': instr.text.trim(),
        });
        await _muat();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e')));
        }
      }
    }
  }

  Future<void> _lihatSesi(Map<String, dynamic> p) async {
    try {
      final d = await Api.instance.get('/api/projects/${p['id']}/sessions');
      final rows = (d['sessions'] as List? ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Ag.bgRaised,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          builder: (_, ctl) => ListView(
            controller: ctl,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text('${p['name']} · ${rows.length} percakapan',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                const Text('Belum ada percakapan di project ini.',
                    style: TextStyle(fontSize: 12, color: Ag.dimmer))
              else
                ...rows.map((s) => ListTile(
                      dense: true,
                      title: Text((s['title'] ?? '').toString(),
                          style: const TextStyle(fontSize: 12.5)),
                      subtitle: Text((s['preview'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenSession?.call((s['id'] ?? '').toString());
                      },
                    )),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            const Expanded(
              child: Text('Projects',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ag.text)),
            ),
            TextButton.icon(
              key: const ValueKey('project-add'),
              onPressed: _buat,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('Project baru', style: TextStyle(fontSize: 11.5)),
              style: TextButton.styleFrom(foregroundColor: Ag.violet),
            ),
          ]),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 1.5, color: Ag.violet),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Gagal memuat: $_err',
                style: const TextStyle(fontSize: 12, color: Ag.danger)),
          )
        else
          Expanded(
            child: _projects.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Belum ada project.\nProject mengelompokkan percakapan dengan '
                        'instruksi bersama (mirip ChatGPT Projects).',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Ag.dimmer, height: 1.5),
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                    children: _projects
                        .map((p) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Panel(
                                onTap: () => _lihatSesi(p),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 10),
                                child: Row(children: [
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: Ag.violet.withOpacity(.16),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                          color: Ag.violet.withOpacity(.4)),
                                    ),
                                    child: const Icon(Icons.folder_outlined,
                                        size: 16, color: Ag.violet),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('${p['name']}',
                                            style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: Ag.text)),
                                        Text(
                                            '${p['sessions'] ?? 0} percakapan'
                                            '${(p['desc'] ?? '').toString().isEmpty ? '' : ' · ${p['desc']}'}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 11, color: Ag.dimmer)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded,
                                        size: 18, color: Ag.dimmer),
                                    onPressed: () async {
                                      await Api.instance.delete('/api/projects/${p['id']}');
                                      await _muat();
                                    },
                                  ),
                                ]),
                              ),
                            ))
                        .toList(),
                  ),
          ),
      ],
    );
  }
}

/// Lembar untuk memasukkan sesi aktif ke sebuah project (atau melepasnya).
Future<void> showAssignProjectSheet(
    BuildContext context, String sessionId, VoidCallback onChanged) async {
  final d = await Api.instance.get('/api/projects');
  final rows = (d['projects'] as List? ?? []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Ag.bgRaised,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          const Text('Masukkan percakapan ke project',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Belum ada project. Buat dulu di menu Projects.',
                  style: TextStyle(fontSize: 12, color: Ag.dimmer)),
            )
          else
            ...rows.map((p) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.folder_outlined, size: 18, color: Ag.violet),
                  title: Text('${p['name']}', style: const TextStyle(fontSize: 12.5)),
                  onTap: () async {
                    await Api.instance.post('/api/projects/assign',
                        {'session_id': sessionId, 'project_id': p['id']});
                    if (context.mounted) Navigator.pop(context);
                    onChanged();
                  },
                )),
          ListTile(
            dense: true,
            leading: const Icon(Icons.folder_off_outlined, size: 18, color: Ag.dimmer),
            title: const Text('Lepas dari project',
                style: TextStyle(fontSize: 12.5, color: Ag.dim)),
            onTap: () async {
              await Api.instance.post('/api/projects/assign',
                  {'session_id': sessionId, 'project_id': null});
              if (context.mounted) Navigator.pop(context);
              onChanged();
            },
          ),
        ],
      ),
    ),
  );
}
