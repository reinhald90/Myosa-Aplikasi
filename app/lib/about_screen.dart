import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'app_version.dart';
import 'features_api.dart';
import 'theme.dart';

/// About Myosa: logo resmi, identitas, kemampuan nyata yang tersedia,
/// dan status koneksi. Tidak ada tombol palsu.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  Map<String, dynamic>? _info;
  List<DoctorCheck> _doctor = [];
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await Api.instance.get('/api/info');
      final doc = await FeaturesApi.instance.doctor();
      if (!mounted) return;
      setState(() {
        _info = info;
        _doctor = (doc['checks'] as List? ?? [])
            .map((e) => DoctorCheck.fromJson((e as Map).cast<String, dynamic>()))
            .toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _err = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final st = AgentSettings.instance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 26, 16, 28),
      children: [
        Center(
          child: Column(
            children: [
              Image.asset('assets/img/myosa_logo.png',
                  width: 110, filterQuality: FilterQuality.high),
              const SizedBox(height: 14),
              const Text('Myosa Agent',
                  style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700, color: Ag.text)),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  StatusPill(
                    label: 'app v${AppVersion.label}',
                    color: Ag.violet,
                    compact: true,
                  ),
                  const SizedBox(width: 6),
                  StatusPill(
                    label: 'backend ${info?['version'] ?? '-'}',
                    color: Ag.sage,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                AppVersion.codename,
                style: TextStyle(
                    fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer),
              ),
              const SizedBox(height: 8),
              const Text(
                'Agent AI yang bekerja di servermu: baca/tulis berkas, jalankan '
                'perintah, memantau layanan, dan mengendalikan HP lewat Termux.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Ag.dim, height: 1.55),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kemampuan aktif', icon: Icons.checklist),
              _cap('Mode kerja', st.modes.isEmpty
                  ? 'dev, eng, ops, cyber, data, riset'
                  : st.modes.keys.join(', ')),
              _cap('Tingkat izin', 'L0 BACA · L1 NORMAL · L2 LEBAR · L3 PENUH'),
              _cap('Kedalaman berpikir', 'normal, dalam, ekstrem'),
              _cap('Tim sub-agen', TeamRole.all.map((e) => e.label).join(', ')),
              _cap('Tool server', 'system_info, port_list, top_procs, git_status, '
                  'find_files, calc, hash_file, service_status, log_tail, docker_ps, '
                  'du_top, shell, ssh, scp'),
              _cap('Kendali HP', 'aksesibilitas (tap/swipe/ketik) + 19 preset Termux:API'),
              _cap('Riwayat', 'tersimpan di server, bisa dicari & dihapus'),
              _cap('Shield', 'fail2ban + ufw, daftar IP diblokir'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('server', icon: Icons.dns_outlined),
              StatRow('Backend', Api.instance.cfg.httpBase.isEmpty
                  ? '-' : Api.instance.cfg.httpBase),
              StatRow('Hostname', (info?['hostname'] ?? '-').toString()),
              StatRow('OS', (info?['os'] ?? '-').toString()),
              StatRow('Model', Api.instance.model.isEmpty ? '-' : Api.instance.model),
              StatRow('Provider', Api.instance.providerName.isEmpty
                  ? '-' : Api.instance.providerName),
              StatRow('Doctor', '${_doctor.where((c) => c.ok).length}/${_doctor.length}'),
              if (_err != null)
                Text('Gagal membaca info: $_err',
                    style: const TextStyle(fontSize: 10.5, color: Ag.danger)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('batas yang perlu diketahui', icon: Icons.info_outline),
              Text(
                '• Eksekusi Termux:API dan backend sekunder butuh HP fisik; '
                'status hanya dilaporkan dari hasil nyata.\n'
                '• Android dapat menghentikan proses background kapan saja.\n'
                '• Failover ditunda saat agent sedang bekerja agar tidak ada '
                'eksekusi ganda.\n'
                '• Aturan keras tidak bisa dibuka lewat izin apa pun.',
                style: TextStyle(fontSize: 11, color: Ag.dim, height: 1.6),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Center(
          child: Text(
            'github.com/reinhald90/Myosa-Agent',
            style: TextStyle(
                fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer),
          ),
        ),
      ],
    );
  }

  Widget _cap(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
            Text(value,
                style: const TextStyle(fontSize: 10.5, color: Ag.dimmer, height: 1.45)),
          ],
        ),
      );
}
