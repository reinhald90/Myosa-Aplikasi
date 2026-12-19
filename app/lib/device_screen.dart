import 'package:flutter/material.dart';

import 'device_service.dart';
import 'theme.dart';

/// Tab HP: status layanan aksesibilitas, sambungan ke backend, dan log perintah.
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key, required this.service});
  final DeviceService service;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  @override
  void initState() {
    super.initState();
    widget.service.addListener(_onChange);
    widget.service.refreshStatus();
  }

  @override
  void dispose() {
    widget.service.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.service;
    final a11yOk = s.a11yRunning;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: [
        Panel(
          accentBorder: !a11yOk,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    a11yOk ? Icons.accessibility_new_rounded : Icons.accessibility_rounded,
                    size: 18,
                    color: a11yOk ? Ag.sage : Ag.clay,
                  ),
                  const SizedBox(width: 9),
                  const Text('Kendali HP',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Tag(a11yOk ? 'AKTIF' : 'BELUM AKTIF',
                      color: a11yOk ? Ag.sage : Ag.clay),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                a11yOk
                    ? 'Agent bisa melihat layar dan menekan tombol. Setiap aksi minta izin dulu di layar chat.'
                    : 'Nyalakan layanan aksesibilitas supaya agent bisa mengendalikan HP. '
                        'Tanpa ini, agent hanya bisa mengerjakan file dan perintah di server.',
                style: const TextStyle(fontSize: 12.5, color: Ag.dim, height: 1.5),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: a11yOk ? 'Buka Pengaturan' : 'Nyalakan Layanan',
                      icon: Icons.settings_accessibility_rounded,
                      tone: a11yOk ? BtnTone.ghost : BtnTone.accent,
                      onPressed: s.openSettings,
                    ),
                  ),
                  const SizedBox(width: 9),
                  SizedBox(
                    width: 48,
                    child: SolidButton(
                      label: '',
                      icon: Icons.refresh_rounded,
                      tone: BtnTone.ghost,
                      onPressed: s.refreshStatus,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          accentBorder: !s.notifRunning,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    s.notifRunning ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
                    size: 18,
                    color: s.notifRunning ? Ag.sage : Ag.clay,
                  ),
                  const SizedBox(width: 9),
                  const Text('Baca Notifikasi',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Tag(s.notifRunning ? 'AKTIF' : 'BELUM AKTIF',
                      color: s.notifRunning ? Ag.sage : Ag.clay),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                s.notifRunning
                    ? 'Agent bisa membaca ringkasan notifikasi terakhir lewat aksi phone "notifications".'
                    : 'Nyalakan izin akses notifikasi supaya agent bisa membaca ringkasan notifikasi terakhir.',
                style: const TextStyle(fontSize: 12.5, color: Ag.dim, height: 1.5),
              ),
              const SizedBox(height: 12),
              SolidButton(
                label: s.notifEnabled ? 'Buka Pengaturan Notifikasi' : 'Nyalakan Izin Notifikasi',
                icon: Icons.notifications_rounded,
                tone: s.notifRunning ? BtnTone.ghost : BtnTone.accent,
                onPressed: s.openNotificationSettings,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('sambungan ke backend', icon: Icons.cable_rounded),
              StatRow('Perangkat', s.model.isEmpty ? 'tidak diketahui' : s.model),
              StatRow('Android SDK', s.androidSdk == 0 ? '-' : s.androidSdk.toString()),
              StatRow('Aksesibilitas', s.a11yEnabled ? 'diizinkan' : 'belum diizinkan',
                  valueColor: s.a11yEnabled ? Ag.sage : Ag.clay),
              StatRow('Layanan', s.a11yRunning ? 'berjalan' : 'mati',
                  valueColor: s.a11yRunning ? Ag.sage : Ag.danger),
              StatRow('Server', s.connected ? 'tersambung' : 'terputus',
                  valueColor: s.connected ? Ag.sage : Ag.danger),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SolidButton(
                      label: s.connected ? 'Putuskan' : 'Sambungkan HP',
                      icon: s.connected ? Icons.link_off_rounded : Icons.link_rounded,
                      tone: s.connected ? BtnTone.ghost : BtnTone.accent,
                      onPressed: s.connected ? s.disconnect : s.connect,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                s.statusText,
                style: const TextStyle(fontSize: 11, color: Ag.dimmer),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('log perintah', icon: Icons.receipt_long_rounded,
                  trailing: s.log.isEmpty
                      ? null
                      : Text('${s.log.length}',
                          style: const TextStyle(fontSize: 10, color: Ag.dimmer))),
              if (s.log.isEmpty)
                const Text('Belum ada perintah.',
                    style: TextStyle(fontSize: 12, color: Ag.dimmer))
              else
                ...s.log.map((l) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        l,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: Ag.dim,
                          height: 1.4,
                        ),
                      ),
                    )),
            ],
          ),
        ),
      ],
    );
  }
}
