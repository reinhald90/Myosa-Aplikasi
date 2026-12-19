import 'package:flutter/material.dart';

import 'failover.dart';
import 'termux_api.dart';
import 'theme.dart';

/// Halaman backend sekunder: jalankan backend Myosa di dalam Termux (Android).
///
/// Jujur soal batas: Android bisa menghentikan proses background, jadi status
/// hanya dilaporkan dari hasil nyata (health check + log), bukan janji.
class SecondaryScreen extends StatefulWidget {
  const SecondaryScreen({super.key});

  @override
  State<SecondaryScreen> createState() => _SecondaryScreenState();
}

class _SecondaryScreenState extends State<SecondaryScreen> {
  final _url = TextEditingController();
  final _port = TextEditingController();
  String _msg = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final sec = SecondaryBackend.instance;
    sec.addListener(_onChange);
    _url.text = sec.baseUrl;
    _port.text = sec.port.toString();
    sec.refreshHealth();
  }

  @override
  void dispose() {
    SecondaryBackend.instance.removeListener(_onChange);
    _url.dispose();
    _port.dispose();
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  Future<void> _act(Future<String> Function() fn) async {
    setState(() {
      _busy = true;
      _msg = '';
    });
    final m = await fn();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = m;
    });
  }

  Future<void> _save() async {
    final p = int.tryParse(_port.text.trim());
    if (p == null || p < 1024 || p > 65535) {
      setState(() => _msg = 'Port harus 1024–65535');
      return;
    }
    await FailoverManager.instance.save(secondary: _url.text);
    await SecondaryBackend.instance.savePort(p);
    if (!mounted) return;
    setState(() => _msg = 'Konfigurasi sekunder disimpan');
  }

  @override
  Widget build(BuildContext context) {
    final sec = SecondaryBackend.instance;
    final t = TermuxApi.instance;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Backend sekunder berjalan di Termux pada HP. Dipakai hanya bila VPS '
                'tidak sehat. Android dapat menghentikan proses background kapan saja, '
                'jadi aplikasi hanya melaporkan status yang benar-benar terbaca.',
                style: TextStyle(fontSize: 11.5, color: Ag.dimmer, height: 1.45),
              ),
              const SizedBox(height: 10),
              StatRow('Termux', t.installed ? 'terpasang' : 'tidak terpasang',
                  valueColor: t.installed ? Ag.sage : Ag.danger),
              StatRow('RUN_COMMAND', t.runPermission ? 'diizinkan' : 'belum',
                  valueColor: t.runPermission ? Ag.sage : Ag.danger),
              StatRow('Terpasang', sec.installed ? 'ya' : 'belum',
                  valueColor: sec.installed ? Ag.sage : Ag.dimmer),
              StatRow('Status', sec.status),
              if (sec.startedAt != null)
                StatRow('Sejak',
                    '${DateTime.now().difference(sec.startedAt!).inMinutes} menit'),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('konfigurasi', icon: Icons.settings_ethernet),
              TextField(
                controller: _url,
                style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                decoration: const InputDecoration(hintText: 'http://127.0.0.1:8788'),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: _port,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontFamily: Ag.mono, fontSize: 12),
                      decoration: const InputDecoration(hintText: 'port'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Simpan',
                      tone: BtnTone.ghost,
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(sec.runCommandHint,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kontrol', icon: Icons.play_circle_outline),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Install',
                      icon: Icons.download,
                      busy: _busy && !sec.installed,
                      onPressed: () => _act(sec.installTermux),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Start',
                      icon: Icons.play_arrow,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.start),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Stop',
                      icon: Icons.stop,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.stop),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: 'Cek health',
                      icon: Icons.health_and_safety,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(() async {
                        await sec.refreshHealth();
                        return sec.status;
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SolidButton(
                      label: 'Lihat log',
                      icon: Icons.receipt_long,
                      tone: BtnTone.ghost,
                      onPressed: () => _act(sec.refreshLog),
                    ),
                  ),
                ],
              ),
              if (_msg.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_msg, style: const TextStyle(fontSize: 11, color: Ag.dim)),
              ],
              if (sec.log.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 160),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Ag.field,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Ag.line),
                  ),
                  child: SingleChildScrollView(
                    child: Text(sec.log,
                        style: const TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 9.5,
                            height: 1.4,
                            color: Ag.dimmer)),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('urutan failover', icon: Icons.alt_route),
              Text(
                '1. Aplikasi memakai VPS selama sehat.\n'
                '2. Setelah 2 pemeriksaan gagal, aplikasi pindah ke sekunder (bila sehat).\n'
                '3. Saat VPS pulih, aplikasi kembali ke VPS.\n'
                '4. Perpindahan ditunda bila agent sedang bekerja atau ada izin menggantung, '
                'supaya tidak ada eksekusi ganda.',
                style: TextStyle(fontSize: 11, color: Ag.dim, height: 1.55),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
