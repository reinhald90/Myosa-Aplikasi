import 'package:flutter/material.dart';

import 'theme.dart';

/// Panel "eksekusi automasi" di chat: daftar langkah dengan status nyata
/// (Completed / Running / Failed) — gaya kartu progres ala Alight Motion.
///
/// Data berasal dari event tool `app` (args + output) yang benar-benar
/// dijalankan di HP; tidak ada langkah karangan.
class AutomationProgressCard extends StatelessWidget {
  const AutomationProgressCard({
    super.key,
    required this.title,
    required this.steps,
    this.running = false,
    this.error = '',
  });

  final String title;
  final List<AutomationStep> steps;
  final bool running;
  final String error;

  @override
  Widget build(BuildContext context) {
    final okAll = !running && error.isEmpty && steps.every((s) => s.ok);
    return Container(
      key: const ValueKey('automation-card'),
      margin: const EdgeInsets.only(bottom: 12, left: 31),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Ag.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: running
                ? Ag.violet.withOpacity(.5)
                : okAll
                    ? Ag.sage.withOpacity(.45)
                    : Ag.danger.withOpacity(.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(running ? Icons.autorenew_rounded : (okAll ? Icons.check_circle_outline : Icons.error_outline),
                size: 16,
                color: running ? Ag.violet : (okAll ? Ag.sage : Ag.danger)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700, color: Ag.text)),
            ),
            if (running)
              const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: Ag.violet)),
          ]),
          const SizedBox(height: 8),
          for (final s in steps) _row(s),
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(error,
                  style: const TextStyle(fontSize: 11.5, color: Ag.danger, height: 1.4)),
            ),
        ],
      ),
    );
  }

  Widget _row(AutomationStep s) {
    final color = s.running ? Ag.violet : (s.ok ? Ag.sage : Ag.danger);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(
            s.running
                ? Icons.radio_button_checked
                : s.ok
                    ? Icons.check_rounded
                    : Icons.close_rounded,
            size: 13,
            color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.label,
                style: const TextStyle(fontSize: 12, color: Ag.text, height: 1.35)),
            if (s.detail.isNotEmpty)
              Text(s.detail,
                  style: const TextStyle(
                      fontSize: 10.5, color: Ag.dimmer, fontFamily: Ag.mono)),
          ]),
        ),
        Text(s.running ? 'Running' : (s.ok ? 'Completed' : 'Failed'),
            style: TextStyle(
                fontSize: 10, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

class AutomationStep {
  const AutomationStep(this.label, {this.ok = true, this.running = false, this.detail = ''});
  final String label;
  final bool ok;
  final bool running;
  final String detail;
}

/// Susun langkah tampilan dari satu bubble tool `app` (args + output).
/// Hanya langkah yang benar-benar dilakukan (sesuai aksi dan hasilnya).
AutomationProgressCard automationFromBubble({
  required String argsPreview,
  required String output,
  required bool pending,
  required bool ok,
}) {
  final action = _field(argsPreview, 'action');
  final pkg = _field(argsPreview, 'package');
  final url = _field(argsPreview, 'url');
  final paths = _field(argsPreview, 'paths', raw: true);
  final title = switch (action) {
    'open' => 'Membuka ${pkg.isEmpty ? 'aplikasi' : pkg}',
    'info' => 'Cek aplikasi ${pkg.isEmpty ? '' : pkg}'.trim(),
    'list' => 'Daftar aplikasi',
    'deeplink' => 'Buka link ${url.isEmpty ? '' : url}'.trim(),
    'share_files' => 'Bagikan berkas',
    'activity' => 'Buka layar ${_field(argsPreview, 'activity')}',
    'status' => 'Status automasi',
    'settings' => 'Pengaturan ${pkg.isEmpty ? 'aplikasi' : pkg}',
    _ => 'Automasi aplikasi',
  };
  final steps = <AutomationStep>[
    AutomationStep('Menyiapkan aksi: ${action.isEmpty ? 'app' : action}', ok: true),
  ];
  if (pkg.isNotEmpty) {
    steps.add(AutomationStep('Target: $pkg', ok: true));
  }
  // paths: daftar dipisah koma ("paths=/a.jpg,/b.jpg,/c.jpg") atau "[a, b]".
  final rawPaths = paths.startsWith('[') ? paths.substring(1, paths.length - 1) : paths;
  final nPaths = rawPaths.split(',').where((e) => e.trim().isNotEmpty).length;
  if (nPaths > 0) {
    steps.add(AutomationStep('Menyiapkan $nPaths berkas', ok: true));
  }
  // Langkah aksi selalu menyebut nama aksi agar jelas apa yang dijalankan.
  if (!steps.any((s) => s.label.contains(action))) {
    steps.insert(0, AutomationStep('Aksi: $action', ok: true));
  }
  if (pending) {
    steps.add(const AutomationStep('Menjalankan di HP', running: true));
  } else {
    final firstLine = output.trim().split('\n').first;
    steps.add(AutomationStep(
      ok ? 'Selesai' : 'Gagal',
      ok: ok,
      detail: firstLine.length > 120 ? '${firstLine.substring(0, 120)}…' : firstLine,
    ));
  }
  return AutomationProgressCard(
    title: title,
    steps: steps,
    running: pending,
    error: pending || ok ? '' : output.trim(),
  );
}

String _field(String argsPreview, String key, {bool raw = false}) {
  if (raw) {
    // Bentuk list: "paths=[a.jpg, b.jpg, c.jpg]"
    final m = RegExp('$key=\\[([^\\]]*)\\]').firstMatch(argsPreview);
    if (m != null) return m.group(1)!.trim();
    // Bentuk polos sampai field berikutnya: "paths=/a.jpg,/b.jpg, mime=*/*"
    final m2 = RegExp('$key=(.*?)(?=, [a-z_]+=|'
        r'$)').firstMatch(argsPreview);
    if (m2 != null) return m2.group(1)!.trim();
  }
  final m = RegExp('$key=([^,]+)').firstMatch(argsPreview);
  return (m?.group(1) ?? '').trim();
}
