import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'markdown_view.dart';
import 'theme.dart';

/// Tab Agent: mode kerja, tingkat izin, kedalaman berpikir, Doctor, Shield,
/// catatan, dan tim 6 sub-agen. Semua data dari backend nyata.
class AgentScreen extends StatefulWidget {
  const AgentScreen({super.key, required this.sessionId});
  final String Function() sessionId;

  @override
  State<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends State<AgentScreen> {
  bool _loading = true;
  String? _error;
  List<DoctorCheck> _doctor = [];
  Map<String, String> _shield = {};
  List<String> _notes = [];
  TeamResult? _team;
  bool _teamBusy = false;
  final Set<String> _running = {};
  final _tugas = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tugas.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AgentSettings.instance.load(sessionId: widget.sessionId());
      final d = await Api.instance.get('/api/doctor');
      final s = await Api.instance.get('/api/shield');
      final n = await Api.instance.get('/api/notes', {'limit': '8'});
      if (!mounted) return;
      setState(() {
        _doctor = (d['checks'] as List? ?? [])
            .map((e) => DoctorCheck.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
        _shield = (s as Map).map((k, v) => MapEntry(k.toString(), v.toString()));
        _notes = (n['notes'] as List? ?? [])
            .map((e) => ((e as Map)['line'] ?? '').toString())
            .toList();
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

  Future<void> _set({String? mode, int? perm, String? deep}) async {
    final prev = (AgentSettings.instance.mode, AgentSettings.instance.perm,
        AgentSettings.instance.deep);
    setState(() {
      if (mode != null) AgentSettings.instance.mode = mode;
      if (perm != null) AgentSettings.instance.perm = perm;
      if (deep != null) AgentSettings.instance.deep = deep;
    });
    try {
      await AgentSettings.instance.save(
        mode: mode, perm: perm, deep: deep, sessionId: widget.sessionId());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        AgentSettings.instance.mode = prev.$1;
        AgentSettings.instance.perm = prev.$2;
        AgentSettings.instance.deep = prev.$3;
      });
      _snack('Gagal menyimpan: $e');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _runTeam() async {
    final t = _tugas.text.trim();
    if (t.isEmpty) return _snack('Isi tugas dulu');
    setState(() {
      _teamBusy = true;
      _running.clear();
      _team = null;
    });
    try {
      final r = await Api.instance.post('/api/team', {
        'tugas': t,
        'session_id': widget.sessionId(),
      });
      if (!mounted) return;
      setState(() {
        _team = TeamResult.fromJson(r);
        _teamBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _teamBusy = false);
      _snack('Tim gagal jalan: $e');
    }
  }

  Future<void> _addNote() async {
    final t = _note.text.trim();
    if (t.isEmpty) return;
    try {
      await Api.instance.post('/api/notes', {'text': t});
      _note.clear();
      await _load();
      _snack('Catatan disimpan');
    } catch (e) {
      _snack('Gagal: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: _Loader(label: 'Loading agent...'));
    if (_error != null) {
      return _ErrorPane(message: _error!, onRetry: _load);
    }
    final st = AgentSettings.instance;
    final perm = st.perm;

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 24),
      children: [
        // ---------------------------------------------- mode kerja
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('mode kerja', icon: Icons.tune),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: st.modes.keys.map((m) {
                  final on = st.mode == m;
                  return _Seg(
                    label: m.toUpperCase(),
                    selected: on,
                    onTap: () => _set(mode: m),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Text(st.modeLabel(st.mode),
                  style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ---------------------------------------------- izin L0-L3
        Panel(
          accentBorder: perm >= 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('tingkat izin', icon: Icons.shield_outlined),
              Row(
                children: List.generate(4, (i) {
                  final on = perm == i;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i == 3 ? 0 : 6),
                      child: _Seg(
                        label: 'L$i',
                        selected: on,
                        danger: i == 3,
                        onTap: () => _set(perm: i),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              Text('L$perm ${st.permName()} — ${st.permDesc()}',
                  style: const TextStyle(fontSize: 11.5, color: Ag.dim, height: 1.4)),
              if (perm >= 3) ...[
                const SizedBox(height: 6),
                const Text(
                  'L3 memberi agent kontrol infrastruktur. Aturan keras tetap diblokir '
                  'permanen (hapus root, format disk, matikan SSH/firewall, hapus log).',
                  style: TextStyle(fontSize: 11, color: Ag.danger, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ---------------------------------------------- deep thinking
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kedalaman berpikir', icon: Icons.psychology_outlined),
              Row(
                children: ['normal', 'dalam', 'ekstrem'].map((d) {
                  final on = st.deep == d;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: d == 'ekstrem' ? 0 : 6),
                      child: _Seg(
                        label: d.toUpperCase(),
                        selected: on,
                        onTap: () => _set(deep: d),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ---------------------------------------------- tim 6 agen
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('tim 6 sub-agen', icon: Icons.groups_outlined),
              TextField(
                controller: _tugas,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(fontSize: 12.5, height: 1.4),
                decoration: const InputDecoration(
                  hintText: 'Tugas untuk tim, mis. "tambah uji untuk endpoint device"',
                ),
              ),
              const SizedBox(height: 8),
              if (_teamBusy)
                Row(
                  children: [
                    const SizedBox(
                      width: 12, height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.8, color: Ag.violet),
                    ),
                    const SizedBox(width: 8),
                    Text('6 agen bekerja... ${_running.length}/6 selesai',
                        style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
                  ],
                )
              else
                SolidButton(
                  label: 'Jalankan tim',
                  icon: Icons.play_arrow,
                  expand: true,
                  onPressed: _team == null ? _runTeam : _runTeam,
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: TeamRole.all.map((r) {
                  final done = _team?.hasil.containsKey(r.id) == true;
                  return Tag(r.label, color: done ? Ag.sage : Ag.dimmer);
                }).toList(),
              ),
              if (_team != null) ...[
                const SizedBox(height: 10),
                Text('hasil (${_team!.elapsed}s) — usulan, belum diterapkan',
                    style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
                const SizedBox(height: 6),
                ...TeamRole.all.map((r) {
                  final out = _team!.hasil[r.id] ?? '';
                  if (out.isEmpty) return const SizedBox.shrink();
                  return _RoleResult(role: r, body: out);
                }),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ---------------------------------------------- doctor
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('doctor',
                  icon: Icons.medical_services_outlined,
                  trailing: Text('${_doctor.where((c) => c.ok).length}/${_doctor.length}',
                      style: const TextStyle(fontSize: 10, color: Ag.dimmer))),
              if (_doctor.isEmpty)
                const Text('Belum ada hasil.', style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ..._doctor.map((c) => Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(c.ok ? Icons.check : Icons.close,
                              size: 12, color: c.ok ? Ag.sage : Ag.danger),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.name, style: const TextStyle(fontSize: 11.5)),
                                Text(c.detail,
                                    style: const TextStyle(
                                        fontFamily: Ag.mono,
                                        fontSize: 10.5,
                                        color: Ag.dimmer)),
                                if (!c.ok && c.hint.isNotEmpty)
                                  Text('→ ${c.hint}',
                                      style: const TextStyle(fontSize: 10.5, color: Ag.clay)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )),
              const SizedBox(height: 6),
              SolidButton(
                label: 'Periksa ulang',
                icon: Icons.refresh,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: _load,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ---------------------------------------------- shield + notes
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('shield', icon: Icons.security),
              StatRow('fail2ban', _shield['fail2ban'] ?? '-',
                  valueColor: (_shield['fail2ban'] ?? '') == 'active' ? Ag.sage : Ag.danger),
              StatRow('IP diblokir', _shield['banned'] ?? '0'),
              StatRow('firewall', _shield['ufw'] ?? '-'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('catatan', icon: Icons.sticky_note_2_outlined),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _note,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(hintText: 'catatan singkat'),
                      onSubmitted: (_) => _addNote(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SolidButton(label: 'Simpan', onPressed: _addNote),
                ],
              ),
              const SizedBox(height: 8),
              if (_notes.isEmpty)
                const Text('Belum ada catatan.',
                    style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ..._notes.map((n) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(n,
                          style: const TextStyle(
                              fontFamily: Ag.mono,
                              fontSize: 10.5,
                              color: Ag.dim,
                              height: 1.4)),
                    )),
            ],
          ),
        ),
      ],
    );
  }
}

class _Seg extends StatelessWidget {
  const _Seg({
    required this.label,
    required this.selected,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = danger ? Ag.danger : Ag.violet;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.withOpacity(.14) : Ag.field,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: selected ? c : Ag.line),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: Ag.mono,
              fontSize: 10.5,
              letterSpacing: .5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c : Ag.dimmer,
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleResult extends StatefulWidget {
  const _RoleResult({required this.role, required this.body});
  final TeamRole role;
  final String body;

  @override
  State<_RoleResult> createState() => _RoleResultState();
}

class _RoleResultState extends State<_RoleResult> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              child: Row(
                children: [
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      size: 14, color: Ag.dimmer),
                  const SizedBox(width: 5),
                  Text(widget.role.label,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('${widget.body.length}',
                      style: const TextStyle(
                          fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
                ],
              ),
            ),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 0, 9, 9),
              child: MarkdownView(widget.body, compact: true),
            ),
        ],
      ),
    );
  }
}

class _Loader extends StatelessWidget {
  const _Loader({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(
          width: 18, height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet),
        ),
        const SizedBox(height: 12),
        Text(label, style: const TextStyle(fontFamily: Ag.mono, fontSize: 11, color: Ag.dimmer)),
      ],
    );
  }
}

class _ErrorPane extends StatelessWidget {
  const _ErrorPane({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 22, color: Ag.danger),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Ag.dim)),
            const SizedBox(height: 12),
            SolidButton(label: 'Coba lagi', icon: Icons.refresh, onPressed: onRetry),
          ],
        ),
      ),
    );
  }
}
