import 'package:flutter/material.dart';

import 'device_service.dart';
import 'termux_api.dart';
import 'theme.dart';

/// Tab HP: status layanan HP, terminal kendali (aksesibilitas), dan
/// jembatan Termux:API untuk info perangkat / kamera / sensor.
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key, required this.service});
  final DeviceService service;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  String? _busyPreset;
  TermuxResult? _last;

  /// Preset yang ditampilkan sebagai tombol: (id, label)
  static const _quick = [
    ('device_info', 'Info perangkat'),
    ('battery', 'Baterai'),
    ('storage', 'Penyimpanan'),
    ('network', 'Jaringan'),
    ('sensors', 'Sensor'),
    ('toast', 'Toast'),
    ('vibrate', 'Getar'),
  ];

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

  Future<void> _run(String preset) async {
    setState(() => _busyPreset = preset);
    final r = await widget.service.runTermux(preset);
    if (!mounted) return;
    setState(() {
      _busyPreset = null;
      _last = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.service;
    final t = TermuxApi.instance;
    final a11yOk = s.a11yRunning;

    return ListView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
      children: [
        // ------------------------------------------------ termux bridge
        Panel(
          accentBorder: !t.ready,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(t.ready ? Icons.check_box_outlined : Icons.check_box_outline_blank,
                      size: 16, color: t.ready ? Ag.sage : Ag.clay),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Jembatan Termux:API',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 6),
                  Tag(t.ready ? 'SIAP' : 'BELUM SIAP',
                      color: t.ready ? Ag.sage : Ag.clay),
                ],
              ),
              const SizedBox(height: 10),
              StatRow('Termux', t.installed ? 'terpasang' : 'tidak terpasang',
                  valueColor: t.installed ? Ag.sage : Ag.danger),
              StatRow('RUN_COMMAND', t.runPermission ? 'diizinkan' : 'belum',
                  valueColor: t.runPermission ? Ag.sage : Ag.danger),
              StatRow('Aksi sensitif', s.allowSensitive ? 'diizinkan' : 'dimatikan',
                  valueColor: s.allowSensitive ? Ag.clay : Ag.dimmer),
              const SizedBox(height: 10),
              if (!t.installed) ...[
                const Text(
                  'Pasang Termux (F-Droid) dan Termux:API, lalu buka lagi tab ini.',
                  style: TextStyle(fontSize: 11.5, color: Ag.dim, height: 1.45),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SolidButton(
                        label: 'Buka Termux',
                        icon: Icons.open_in_new,
                        tone: BtnTone.ghost,
                        onPressed: t.openTermux,
                      ),
                    ),
                  ],
                ),
              ] else if (!t.runPermission) ...[
                const Text(
                  'Beri izin RUN_COMMAND ke Myosa Agent di halaman izin Termux '
                  '(Settings > Apps > Termux > izin, atau Termux > preferences).',
                  style: TextStyle(fontSize: 11.5, color: Ag.dim, height: 1.45),
                ),
                const SizedBox(height: 10),
                SolidButton(
                  label: 'Buka Izin Termux',
                  icon: Icons.lock_open,
                  expand: true,
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final ok = await t.openTermuxPermissionSettings();
                    if (!ok) {
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Tidak bisa membuka pengaturan Termux')),
                      );
                    }
                  },
                ),
              ],
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: s.allowSensitive,
                onChanged: s.setAllowSensitive,
                title: const Text('Izinkan aksi sensitif',
                    style: TextStyle(fontSize: 12.5)),
                subtitle: const Text(
                  'kamera, lokasi, kontak, SMS, clipboard, TTS',
                  style: TextStyle(fontSize: 11, color: Ag.dimmer),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ preset tombol
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('jalankan preset', icon: Icons.bolt_outlined),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _quick.map((e) {
                  final busy = _busyPreset == e.$1;
                  final enabled = t.ready && _busyPreset == null;
                  return InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: enabled ? () => _run(e.$1) : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: Ag.field,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Ag.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (busy)
                            const SizedBox(
                              width: 10, height: 10,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: Ag.violet),
                            )
                          else
                            Icon(Icons.play_arrow,
                                size: 12,
                                color: enabled ? Ag.violet : Ag.dimmer),
                          const SizedBox(width: 5),
                          Text(e.$2,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: enabled ? Ag.text : Ag.dimmer,
                              )),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (_last != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Ag.field,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: _last!.ok ? Ag.line : Ag.danger.withOpacity(.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(_last!.ok ? Icons.check : Icons.error_outline,
                              size: 13, color: _last!.ok ? Ag.sage : Ag.danger),
                          const SizedBox(width: 6),
                          Text(_last!.ok ? 'hasil' : 'gagal',
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: .8,
                                fontWeight: FontWeight.w700,
                                color: _last!.ok ? Ag.sage : Ag.danger,
                              )),
                          const Spacer(),
                          if (_last!.ok)
                            Text('exit ${_last!.exit}',
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 9.5,
                                    color: Ag.dimmer)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _last!.summary,
                        style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 11,
                          height: 1.45,
                          color: Ag.dim,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ terminal kendali
        Panel(
          accentBorder: !a11yOk,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(a11yOk ? Icons.touch_app : Icons.touch_app_outlined,
                      size: 16, color: a11yOk ? Ag.sage : Ag.clay),
                  const SizedBox(width: 8),
                  const Text('Kendali layar',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Tag(a11yOk ? 'AKTIF' : 'MATI', color: a11yOk ? Ag.sage : Ag.clay),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Tap, swipe, ketik, dan baca pohon UI. Dipakai agent lewat tool phone.',
                style: TextStyle(fontSize: 11.5, color: Ag.dimmer, height: 1.4),
              ),
              const SizedBox(height: 10),
              SolidButton(
                label: a11yOk ? 'Aksesibilitas aktif' : 'Buka Aksesibilitas',
                icon: Icons.accessibility_new,
                tone: a11yOk ? BtnTone.ghost : BtnTone.accent,
                expand: true,
                onPressed: s.openSettings,
              ),
              const SizedBox(height: 6),
              SolidButton(
                label: s.notifRunning ? 'Notifikasi aktif' : 'Izin Notifikasi',
                icon: Icons.notifications_none,
                tone: BtnTone.ghost,
                expand: true,
                onPressed: s.openNotificationSettings,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ sambungan backend
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('kanal backend', icon: Icons.cable_outlined),
              StatRow('Perangkat', s.model.isEmpty ? 'tidak diketahui' : s.model),
              StatRow('Android SDK', s.androidSdk == 0 ? '-' : s.androidSdk.toString()),
              StatRow('Server', s.connected ? 'tersambung' : 'terputus',
                  valueColor: s.connected ? Ag.sage : Ag.danger),
              if (s.statusText.isNotEmpty)
                StatRow('Status', s.statusText, valueColor: Ag.dimmer),
              const SizedBox(height: 10),
              SolidButton(
                label: s.connected ? 'Putuskan' : 'Sambungkan HP',
                icon: s.connected ? Icons.link_off : Icons.link,
                tone: s.connected ? BtnTone.ghost : BtnTone.accent,
                expand: true,
                onPressed: s.connected ? s.disconnect : s.connect,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ------------------------------------------------ log
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('log perintah', icon: Icons.receipt_long,
                  trailing: s.log.isEmpty
                      ? null
                      : Text('${s.log.length}',
                          style: const TextStyle(fontSize: 10, color: Ag.dimmer))),
              if (s.log.isEmpty)
                const Text('Belum ada perintah.',
                    style: TextStyle(fontSize: 11.5, color: Ag.dimmer))
              else
                ...s.log.take(30).map((l) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        l,
                        style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 10.5,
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
