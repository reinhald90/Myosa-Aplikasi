import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'chat_mode.dart';
import 'notif_service.dart';
import 'features_api.dart';
import 'theme.dart';

/// Settings & Permissions: mode, izin L0–L3, kedalaman berpikir, Doctor,
/// Shield, catatan, ekspor, dan informasi provider aktif.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _loading = true;
  String? _error;
  List<DoctorCheck> _doctor = [];
  Map<String, String> _shield = {};
  List<String> _notes = [];
  final _note = TextEditingController();
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AgentSettings.instance.load(sessionId: Api.instance.cfg.sessionId);
      await ChatModeStore.instance.load();
      final d = await Api.instance.get('/api/doctor');
      final s = await Api.instance.get('/api/shield');
      final n = await Api.instance.get('/api/notes', {'limit': '10'});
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
    try {
      await AgentSettings.instance.save(
        mode: mode, perm: perm, deep: deep,
        sessionId: Api.instance.cfg.sessionId,
      );
      if (mounted) setState(() => _msg = 'Tersimpan');
    } catch (e) {
      if (mounted) setState(() => _msg = 'Gagal: $e');
    }
  }

  Future<void> _export() async {
    try {
      final path = await FeaturesApi.instance.exportChat(Api.instance.cfg.sessionId);
      if (mounted) setState(() => _msg = 'Diekspor: $path');
    } catch (e) {
      if (mounted) setState(() => _msg = 'Gagal ekspor: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: Ag.violet)),
            SizedBox(height: 10),
            Text('Loading settings...',
                style: TextStyle(fontFamily: Ag.mono, fontSize: 10.5, color: Ag.dimmer)),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(fontSize: 12, color: Ag.danger)),
            const SizedBox(height: 10),
            SolidButton(label: 'Coba lagi', icon: Icons.refresh, onPressed: _load),
          ],
        ),
      );
    }

    final st = AgentSettings.instance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        Panel(
          key: const ValueKey('chat-mode-panel'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('tampilan percakapan', icon: Icons.chat_bubble_outline),
              AnimatedBuilder(
                animation: ChatModeStore.instance,
                builder: (_, __) {
                  final cur = ChatModeStore.instance.mode;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: ChatMode.values
                            .map((m) => _seg(m.label, cur == m,
                                () => ChatModeStore.instance.set(m)))
                            .toList(),
                      ),
                      const SizedBox(height: 8),
                      Text(cur.desc,
                          style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('mode kerja', icon: Icons.tune),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: st.modes.keys
                    .map((m) => _seg(m.toUpperCase(), st.mode == m,
                        () => _set(mode: m)))
                    .toList(),
              ),
              const SizedBox(height: 8),
              Text(st.modeLabel(st.mode),
                  style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          accentBorder: st.perm >= 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('izin (permission L0–L3)', icon: Icons.shield_outlined),
              Row(
                children: List.generate(4, (i) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: i == 3 ? 0 : 6),
                      child: _seg('L$i', st.perm == i, () => _set(perm: i),
                          danger: i == 3),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              Text('L${st.perm} ${st.permName()} — ${st.permDesc()}',
                  style: const TextStyle(fontSize: 11.5, color: Ag.dim, height: 1.4)),
              const SizedBox(height: 6),
              const Text(
                'Aturan keras selalu diblokir: hapus root/home, format disk, matikan '
                'server, matikan SSH/firewall, hapus akun, hapus log.',
                style: TextStyle(fontSize: 10.5, color: Ag.danger, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kedalaman berpikir', icon: Icons.psychology_outlined),
              Row(
                children: ['normal', 'dalam', 'ekstrem']
                    .map((d) => Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: d == 'ekstrem' ? 0 : 6),
                            child: _seg(d.toUpperCase(), st.deep == d,
                                () => _set(deep: d)),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('doctor', icon: Icons.medical_services_outlined,
                  trailing: Text('${_doctor.where((c) => c.ok).length}/${_doctor.length}',
                      style: const TextStyle(fontSize: 10, color: Ag.dimmer))),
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
                                      fontSize: 10,
                                      color: Ag.dimmer)),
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
              const SectionLabel('catatan & ekspor', icon: Icons.sticky_note_2_outlined),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _note,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(hintText: 'catatan singkat'),
                      onSubmitted: (_) async {
                        if (_note.text.trim().isEmpty) return;
                        await Api.instance
                            .post('/api/notes', {'text': _note.text.trim()});
                        _note.clear();
                        await _load();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  SolidButton(
                    label: 'Simpan',
                    onPressed: () async {
                      if (_note.text.trim().isEmpty) return;
                      await Api.instance.post('/api/notes', {'text': _note.text.trim()});
                      _note.clear();
                      await _load();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._notes.take(6).map((n) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(n,
                        style: const TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 10,
                            color: Ag.dimmer,
                            height: 1.4)),
                  )),
              const SizedBox(height: 8),
              SolidButton(
                label: 'Ekspor percakapan ini',
                icon: Icons.download,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: _export,
              ),
              if (_msg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_msg, style: const TextStyle(fontSize: 10.5, color: Ag.dim)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('notifikasi', icon: Icons.notifications_none),
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Notifikasi lokal',
                            style: TextStyle(fontSize: 12.5, color: Ag.text)),
                        SizedBox(height: 2),
                        Text(
                            'Beri tahu saat jawaban siap, izin diminta, '
                            'dan saat Myosa mengendalikan HP.',
                            style: TextStyle(
                                fontSize: 10.5,
                                color: Ag.dimmer,
                                height: 1.4)),
                      ],
                    ),
                  ),
                  Switch(
                    value: NotifService.instance.enabled,
                    activeColor: Ag.violet,
                    onChanged: (v) async {
                      await NotifService.instance.setEnabled(v);
                      if (v) await NotifService.instance.requestPermission();
                      if (!mounted) return;
                      setState(() {});
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('provider aktif', icon: Icons.memory),
              StatRow('Nama', Api.instance.providerName.isEmpty
                  ? '-' : Api.instance.providerName),
              StatRow('Model', Api.instance.model.isEmpty ? '-' : Api.instance.model),
              StatRow('Base URL', Api.instance.providerBase.isEmpty
                  ? '-' : Api.instance.providerBase),
              StatRow('Token backend',
                  Api.instance.cfg.token.isEmpty ? 'belum diisi' : 'tersimpan',
                  valueColor:
                      Api.instance.cfg.token.isEmpty ? Ag.danger : Ag.sage),
            ],
          ),
        ),
      ],
    );
  }

  Widget _seg(String label, bool selected, VoidCallback onTap, {bool danger = false}) {
    final c = danger ? Ag.danger : Ag.violet;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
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
              fontSize: 10,
              letterSpacing: .4,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c : Ag.dimmer,
            ),
          ),
        ),
      ),
    );
  }
}
