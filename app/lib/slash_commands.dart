import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';

/// Satu perintah garis miring (slash command) gaya Claude/ChatGPT/Codex CLI.
class SlashCommand {
  const SlashCommand({
    required this.name,
    required this.title,
    required this.desc,
    required this.group,
    this.args = '',
    this.icon = Icons.bolt_rounded,
  });

  final String name; // tanpa '/'
  final String title; // ringkasan singkat
  final String desc; // penjelasan panjang
  final String group; // Navigasi | Model | Konteks | Fitur | Sesi | Sistem
  final String args; // petunjuk argumen, mis. '<nama>'
  final IconData icon;

  String get usage => args.isEmpty ? '/$name' : '/$name $args';
}

/// Daftar perintah bawaan Myosa (mirip /help Claude Code).
const List<SlashCommand> kSlashCommands = [
  SlashCommand(
      name: 'help', title: 'Bantuan perintah', group: 'Sistem',
      desc: 'Tampilkan daftar semua perintah garis miring.', icon: Icons.help_outline_rounded),
  SlashCommand(
      name: 'new', title: 'Percakapan baru', group: 'Sesi',
      desc: 'Mulai percakapan baru (riwayat lama tetap tersimpan).', icon: Icons.add_comment_outlined),
  SlashCommand(
      name: 'clear', title: 'Kosongkan konteks', group: 'Sesi',
      desc: 'Hapus riwayat pesan sesi ini dari konteks agent.', icon: Icons.delete_sweep_outlined),
  SlashCommand(
      name: 'compact', title: 'Ringkas percakapan', group: 'Konteks',
      desc: 'Minta agent meringkas percakapan jadi memori agar konteks hemat.',
      icon: Icons.compress_rounded),
  SlashCommand(
      name: 'memory', title: 'Lihat/set memori', group: 'Konteks', args: '[teks]',
      desc: 'Tanpa argumen: tampilkan memori sesi. Dengan teks: simpan sebagai memori.',
      icon: Icons.psychology_outlined),
  SlashCommand(
      name: 'persona', title: 'Ganti persona', group: 'Model', args: '<nama>',
      desc: 'Pakai persona (default, ringkas, mentor, insinyur, kode, kreatif, atau buatanmu).',
      icon: Icons.theater_comedy_outlined),
  SlashCommand(
      name: 'model', title: 'Ganti model', group: 'Model', args: '[nama]',
      desc: 'Tanpa argumen: buka pemilih model. Dengan nama: langsung ganti model.',
      icon: Icons.memory_outlined),
  SlashCommand(
      name: 'mode', title: 'Mode kerja', group: 'Model', args: '<dev|eng|ops|cyber|data|riset>',
      desc: 'Ubah mode kerja agent (coding, insinyur, ops, keamanan, data, riset).',
      icon: Icons.tune_rounded),
  SlashCommand(
      name: 'deep', title: 'Kedalaman berpikir', group: 'Model', args: '<normal|dalam|ekstrem>',
      desc: 'Atur seberapa dalam agent berpikir sebelum menjawab.', icon: Icons.layers_outlined),
  SlashCommand(
      name: 'perm', title: 'Tingkat izin', group: 'Model', args: '<0-3>',
      desc: 'L0 baca-saja, L1 normal, L2 lebar, L3 penuh (infrastruktur).',
      icon: Icons.shield_outlined),
  SlashCommand(
      name: 'mcp', title: 'Server MCP', group: 'Fitur', args: '[status|tools]',
      desc: 'Lihat server MCP terdaftar, status koneksi, dan tool yang tersedia.',
      icon: Icons.extension_outlined),
  SlashCommand(
      name: 'memory-clear', title: 'Hapus memori sesi', group: 'Konteks',
      desc: 'Hapus ringkasan memori untuk percakapan ini.', icon: Icons.cleaning_services_outlined),
  SlashCommand(
      name: 'search', title: 'Cari riwayat', group: 'Fitur', args: '<kata>',
      desc: 'Cari kata di semua percakapan tersimpan.', icon: Icons.search_rounded),
  SlashCommand(
      name: 'stats', title: 'Statistik & biaya', group: 'Fitur',
      desc: 'Tampilkan pemakaian token dan perkiraan biaya.', icon: Icons.bar_chart_rounded),
  SlashCommand(
      name: 'schedule', title: 'Jadwal tugas', group: 'Fitur', args: '[cron | teks]',
      desc: 'Lihat jadwal cron, atau buat jadwal baru: /schedule 0 9 * * * ringkas server.',
      icon: Icons.schedule_rounded),
  SlashCommand(
      name: 'webhook', title: 'Daftar webhook', group: 'Fitur',
      desc: 'Lihat webhook keluar yang aktif.', icon: Icons.webhook_rounded),
  SlashCommand(
      name: 'backup', title: 'Buat backup', group: 'Fitur',
      desc: 'Cadangkan konfigurasi (tanpa rahasia) ke server.', icon: Icons.save_outlined),
  SlashCommand(
      name: 'vault', title: 'Daftar kunci vault', group: 'Fitur',
      desc: 'Lihat nama kunci API tersimpan (nilai tidak pernah ditampilkan).',
      icon: Icons.key_outlined),
  SlashCommand(
      name: 'doctor', title: 'Cek kesehatan', group: 'Sistem',
      desc: 'Jalankan pemeriksaan server: provider, disk, memori, layanan.',
      icon: Icons.health_and_safety_outlined),
  SlashCommand(
      name: 'export', title: 'Ekspor transkrip', group: 'Sesi',
      desc: 'Ekspor percakapan ke Markdown.', icon: Icons.ios_share_rounded),
  SlashCommand(
      name: 'prompts', title: 'Pustaka prompt', group: 'Sesi',
      desc: 'Buka pustaka prompt siap pakai.', icon: Icons.auto_awesome_outlined),
  SlashCommand(
      name: 'status', title: 'Status sesi', group: 'Sistem',
      desc: 'Tampilkan model, persona, mode, izin, dan kedalaman berpikir aktif.',
      icon: Icons.info_outline_rounded),
  SlashCommand(
      name: 'health', title: 'Cek model hidup/mati', group: 'Model', args: '[model...]',
      desc: 'Uji model provider: HIDUP + latensi atau MATI + kode galat. '
          'Tanpa argumen: semua model yang pernah diambil.',
      icon: Icons.monitor_heart_outlined),
];

/// Cocokkan ketikan user dengan perintah. Mengembalikan daftar terurut.
List<SlashCommand> matchSlashCommands(String text) {
  if (!text.startsWith('/')) return const [];
  final body = text.substring(1);
  if (body.contains(' ')) return const [];
  final q = body.toLowerCase();
  final out = kSlashCommands.where((c) => c.name.startsWith(q)).toList();
  // yang persis lebih dulu, lalu nama pendek
  out.sort((a, b) {
    final ea = a.name == q ? 0 : 1;
    final eb = b.name == q ? 0 : 1;
    if (ea != eb) return ea - eb;
    return a.name.length - b.name.length;
  });
  return out;
}

/// Baris saran perintah di atas composer (seperti menu "/" di Claude/ChatGPT).
class SlashCommandMenu extends StatelessWidget {
  const SlashCommandMenu({super.key, required this.items, required this.onPick});

  final List<SlashCommand> items;
  final ValueChanged<SlashCommand> onPick;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('slash-menu'),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Ag.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Ag.line),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6)),
        ],
      ),
      constraints: const BoxConstraints(maxHeight: 280),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: items.length,
        separatorBuilder: (_, __) => const Divider(height: 1, color: Ag.line),
        itemBuilder: (_, i) {
          final c = items[i];
          return InkWell(
            key: ValueKey('slash-item-${c.name}'),
            onTap: () => onPick(c),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(c.icon, size: 16, color: Ag.violet),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('/${c.name}',
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Ag.text)),
                            if (c.args.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: Text(c.args,
                                    style: const TextStyle(
                                        fontFamily: Ag.mono,
                                        fontSize: 11,
                                        color: Ag.dimmer)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(c.title,
                            style: const TextStyle(fontSize: 11, color: Ag.dim)),
                      ],
                    ),
                  ),
                  Text(c.group,
                      style: const TextStyle(fontSize: 9.5, color: Ag.dimmer)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Lembar "/help": daftar semua perintah dikelompokkan.
class SlashHelpSheet extends StatelessWidget {
  const SlashHelpSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<SlashCommand>>{};
    for (final c in kSlashCommands) {
      groups.putIfAbsent(c.group, () => []).add(c);
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      builder: (_, ctl) => ListView(
        controller: ctl,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(children: [
            const Icon(Icons.terminal_rounded, size: 18, color: Ag.violet),
            const SizedBox(width: 8),
            const Text('Perintah garis miring',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${kSlashCommands.length} perintah',
                style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
          ]),
          const SizedBox(height: 4),
          const Text(
            'Ketik "/" di kotak pesan untuk membuka menu, lalu pilih perintahnya.',
            style: TextStyle(fontSize: 11.5, color: Ag.dim),
          ),
          const SizedBox(height: 10),
          for (final g in groups.keys) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Text(g.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 10, letterSpacing: 1.1, color: Ag.dimmer)),
            ),
            ...groups[g]!.map((c) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Ag.panel,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Ag.line),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(c.icon, size: 15, color: Ag.violet),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.usage,
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Ag.text)),
                            const SizedBox(height: 2),
                            Text(c.desc,
                                style: const TextStyle(
                                    fontSize: 11, color: Ag.dim, height: 1.4)),
                          ],
                        ),
                      ),
                    ],
                  ),
                )),
          ],
        ],
      ),
    );
  }
}

/// Ringkasan hasil perintah lokal (ditampilkan sebagai kartu di chat).
class SlashResult {
  const SlashResult(this.title, this.body, {this.ok = true});
  final String title;
  final String body;
  final bool ok;
}

/// Kartu hasil perintah slash (gaya blok output Claude).
class SlashResultCard extends StatelessWidget {
  const SlashResultCard({super.key, required this.result});
  final SlashResult result;

  @override
  Widget build(BuildContext context) {
    final tone = result.ok ? Ag.sage : Ag.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 31),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text('⏺', style: TextStyle(fontSize: 12, color: tone)),
            const SizedBox(width: 7),
            Text(result.title,
                style: TextStyle(
                    fontFamily: Ag.mono,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tone)),
          ]),
          if (result.body.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 17),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('⎿',
                      style: TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 12,
                          height: 1.45,
                          color: Ag.dimmer)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SelectableText(
                      result.body,
                      style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 11.5,
                          height: 1.5,
                          color: Ag.dim),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Eksekutor perintah slash: mengembalikan SlashResult atau null bila
/// perintah butuh aksi UI (diteruskan ke layar chat).
Future<SlashResult?> runSlashCommand(String raw) async {
  final text = raw.trim();
  if (!text.startsWith('/')) return null;
  final parts = text.substring(1).split(RegExp(r'\s+'));
  final name = parts.first.toLowerCase();
  final arg = parts.skip(1).join(' ').trim();
  final api = Api.instance;
  try {
    switch (name) {
      case 'help':
        final g = <String, List<SlashCommand>>{};
        for (final c in kSlashCommands) {
          g.putIfAbsent(c.group, () => []).add(c);
        }
        final buf = StringBuffer();
        for (final k in g.keys) {
          buf.writeln(k.toUpperCase());
          for (final c in g[k]!) {
            buf.writeln('  ${c.usage.padRight(28)} ${c.title}');
          }
        }
        return SlashResult('help', buf.toString().trimRight());
      case 'status':
        final s = await api.get('/api/settings', {'session_id': api.cfg.sessionId});
        final p = await api.get('/api/provider');
        return SlashResult('status', [
          'model      : ${api.model.isEmpty ? (p['model'] ?? '-') : api.model}',
          'provider   : ${p['name'] ?? '-'} (${p['kind_detected'] ?? '-'})',
          'mode       : ${s['mode']}',
          'izin       : L${s['perm']}',
          'kedalaman  : ${s['deep']}',
          'persona    : ${s['persona'] ?? 'default'}',
          'memori     : ${s['memory_chars'] ?? 0} karakter',
          'folder     : ${s['workdir'] ?? '-'}',
        ].join('\n'));
      case 'memory':
        if (arg.isEmpty) {
          final m = await api.get('/api/memory/${api.cfg.sessionId}');
          final sum = (m['summary'] ?? '').toString();
          return SlashResult('memory', sum.isEmpty ? '(belum ada memori untuk sesi ini)' : sum);
        }
        await api.post('/api/memory/${api.cfg.sessionId}', {'summary': arg});
        return SlashResult('memory', 'Memori disimpan (${arg.length} karakter).');
      case 'memory-clear':
        await api.delete('/api/memory/${api.cfg.sessionId}');
        return const SlashResult('memory-clear', 'Memori sesi ini dihapus.');
      case 'persona':
        if (arg.isEmpty) {
          final d = await api.get('/api/personas');
          final list = (d['personas'] as List? ?? [])
              .map((e) => '  ${(e as Map)['name']} — ${e['desc']}')
              .join('\n');
          return SlashResult('persona', 'Persona tersedia:\n$list\n\nPakai: /persona <nama>');
        }
        final r = await api.post('/api/personas/use',
            {'session_id': api.cfg.sessionId, 'persona': arg});
        return SlashResult('persona', 'Persona aktif: ${r['persona']}');
      case 'mode':
        if (!['dev', 'eng', 'ops', 'cyber', 'data', 'riset'].contains(arg)) {
          return const SlashResult('mode', 'Pilih salah satu: dev, eng, ops, cyber, data, riset',
              ok: false);
        }
        await api.put('/api/settings',
            {'session_id': api.cfg.sessionId, 'mode': arg});
        return SlashResult('mode', 'Mode kerja: $arg');
      case 'deep':
        if (!['normal', 'dalam', 'ekstrem'].contains(arg)) {
          return const SlashResult('deep', 'Pilih: normal, dalam, ekstrem', ok: false);
        }
        await api.put('/api/settings',
            {'session_id': api.cfg.sessionId, 'deep': arg});
        return SlashResult('deep', 'Kedalaman berpikir: $arg');
      case 'perm':
        final n = int.tryParse(arg);
        if (n == null || n < 0 || n > 3) {
          return const SlashResult('perm', 'Isi 0-3. L0 baca-saja, L1 normal, L2 lebar, L3 penuh.',
              ok: false);
        }
        await api.put('/api/settings', {'session_id': api.cfg.sessionId, 'perm': n});
        return SlashResult('perm', 'Tingkat izin: L$n');
      case 'mcp':
        if (arg == 'tools') {
          final d = await api.get('/api/mcp/tools');
          final t = (d['tools'] as List? ?? [])
              .map((e) => (e as Map)['function']['name'])
              .join('\n  ');
          return SlashResult('mcp tools', t.isEmpty ? '(tidak ada tool MCP)' : '  $t');
        }
        if (arg == 'status') {
          final d = await api.get('/api/mcp/status');
          final rows = (d['servers'] as List? ?? []).map((e) {
            final m = e as Map;
            return '  ${m['name']} [${m['transport']}] ${m['ok'] == true ? 'OK' : 'GAGAL'}'
                '${(m['tools'] as List? ?? []).isEmpty ? '' : ' — ${(m['tools'] as List).join(', ')}'}';
          }).join('\n');
          return SlashResult('mcp status', rows.isEmpty ? '(belum ada server MCP)' : rows);
        }
        final d = await api.get('/api/mcp');
        final rows = (d['servers'] as List? ?? []).map((e) {
          final m = e as Map;
          return '  ${m['name']} (${m['transport']}) ${m['enabled'] == true ? 'aktif' : 'nonaktif'}';
        }).join('\n');
        return SlashResult('mcp', rows.isEmpty ? '(belum ada server MCP — tambah di Fitur Baru → MCP)' : rows);
      case 'search':
        if (arg.isEmpty) return const SlashResult('search', 'Pakai: /search <kata>', ok: false);
        final d = await api.get('/api/search', {'q': arg});
        final rows = (d['results'] as List? ?? []).map((e) {
          final m = e as Map;
          return '  ${m['title']} (${m['hit_count']} cocok)';
        }).join('\n');
        return SlashResult('search', rows.isEmpty ? 'Tidak ada hasil untuk "$arg".' : rows);
      case 'stats':
        final d = await api.get('/api/stats');
        final t = (d['total'] as Map?) ?? {};
        return SlashResult('stats', [
          'panggilan   : ${t['calls'] ?? 0}',
          'token masuk : ${t['in'] ?? 0}',
          'token keluar: ${t['out'] ?? 0}',
          'biaya (est) : \$${((t['cost'] ?? 0) as num).toStringAsFixed(4)}',
        ].join('\n'));
      case 'schedule':
        if (arg.isEmpty) {
          final d = await api.get('/api/schedules');
          final rows = (d['schedules'] as List? ?? []).map((e) {
            final m = e as Map;
            return '  ${m['name']}  ${m['cron']}  → ${m['prompt']}';
          }).join('\n');
          return SlashResult('schedule', rows.isEmpty
              ? '(belum ada jadwal)\nBuat: /schedule 0 9 * * * ringkas kondisi server'
              : rows);
        }
        final p = arg.split(RegExp(r'\s+'));
        if (p.length < 6) {
          return const SlashResult(
              'schedule',
              'Pakai: /schedule <menit jam hari bulan minggu> <perintah>\n'
              'Contoh: /schedule 0 9 * * * ringkas server',
              ok: false);
        }
        final cron = p.sublist(0, 5).join(' ');
        final prompt = p.sublist(5).join(' ');
        await api.post('/api/schedules', {
          'name': prompt.length > 30 ? '${prompt.substring(0, 30)}…' : prompt,
          'cron': cron,
          'prompt': prompt,
          'session_id': api.cfg.sessionId,
        });
        return SlashResult('schedule', 'Jadwal dibuat: $cron → $prompt');
      case 'webhook':
        final d = await api.get('/api/webhooks');
        final rows = (d['webhooks'] as List? ?? []).map((e) {
          final m = e as Map;
          return '  ${m['name']} → ${m['url_masked']} (${(m['events'] as List? ?? []).join(', ')})';
        }).join('\n');
        return SlashResult('webhook', rows.isEmpty ? '(belum ada webhook)' : rows);
      case 'backup':
        final r = await api.post('/api/backups', {});
        return SlashResult('backup', 'Dibuat: ${r['file']} (${r['bytes']} byte)');
      case 'vault':
        final d = await api.get('/api/vault');
        final rows = (d['keys'] as List? ?? []).map((e) {
          final m = e as Map;
          return '  ${m['name']} = ${m['value_masked']}';
        }).join('\n');
        return SlashResult('vault', rows.isEmpty ? '(vault kosong)' : rows);
      case 'health':
        List<String> target;
        if (arg.isNotEmpty) {
          target = arg.split(RegExp(r'[\s,]+')).where((e) => e.isNotEmpty).toList();
        } else {
          final d = await api.post('/api/models', {});
          target = (d['models'] as List? ?? [])
              .map((e) => '${(e as Map)['id']}')
              .where((e) => e.isNotEmpty)
              .toList();
        }
        if (target.isEmpty) return const SlashResult('health', '(tidak ada model)', ok: false);
        final r = await api.post('/api/models/health', {'models': target, 'timeout': 20});
        final rows = (r['results'] as List? ?? []).map((e) {
          final m = e as Map;
          final ok = m['ok'] == true;
          return '  ${ok ? 'HIDUP' : 'MATI '} ${m['model']}'
              '${ok ? '  ${m['latency_ms']}ms' : '  HTTP ${m['status']} ${m['error'] ?? ''}'.split('\n').first}';
        }).join('\n');
        return SlashResult('health',
            'Hidup ${r['alive']} · Mati ${r['dead']} · total ${r['count']}\n$rows');
      case 'doctor':
        final d = await api.get('/api/doctor');
        final rows = (d['checks'] as List? ?? []).map((e) {
          final m = e as Map;
          return '  ${m['ok'] == true ? 'ok  ' : 'FAIL'} ${m['name']}: ${m['detail']}';
        }).join('\n');
        return SlashResult('doctor', '${d['ok']}/${d['total']} lulus\n$rows');
      case 'model':
        if (arg.isEmpty) {
          return const SlashResult(
            'model',
            'Pakai: /model <nama>  (atau ketuk tombol model di header untuk memilih)',
            ok: false);
        }
        await api.put('/api/provider', {'model': arg});
        await api.saveModel(arg);
        return SlashResult('model', 'Model aktif: $arg');
      case 'new':
      case 'clear':
      case 'export':
      case 'prompts':
        return SlashResult(name, 'Perintah ini ada di menu aplikasi (drawer / tombol aksi).',
            ok: false);
      case 'compact':
        return const SlashResult('compact', 'Pakai perintah agent: minta "ringkas percakapan ini".');
      default:
        return SlashResult(name, 'Perintah tidak dikenal. Ketik /help untuk daftar.',
            ok: false);
    }
  } catch (e) {
    return SlashResult(name, 'Gagal: $e', ok: false);
  }
}
