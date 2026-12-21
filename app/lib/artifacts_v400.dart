import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';
import 'theme.dart';

/// Satu artifact (blok kode/HTML/Mermaid) yang diambil dari jawaban agent.
///
/// Mirip Canvas/ChatGPT Artifacts: jawaban berisi kode panjang muncul sebagai
/// kartu terpisah yang bisa dipratinjau, disalin, dan diekspor.
class Artifact {
  const Artifact({
    required this.id,
    required this.lang,
    required this.kind,
    required this.title,
    required this.code,
    required this.lines,
    required this.chars,
    required this.previewable,
  });

  final String id;
  final String lang;
  final String kind; // code | html | mermaid | markdown
  final String title;
  final String code;
  final int lines;
  final int chars;
  final bool previewable;

  static Artifact fromJson(Map<String, dynamic> j) => Artifact(
        id: (j['id'] ?? '').toString(),
        lang: (j['lang'] ?? 'text').toString(),
        kind: (j['kind'] ?? 'code').toString(),
        title: (j['title'] ?? 'Artifact').toString(),
        code: (j['code'] ?? '').toString(),
        lines: (j['lines'] as num?)?.toInt() ?? 0,
        chars: (j['chars'] as num?)?.toInt() ?? 0,
        previewable: j['previewable'] == true,
      );
}

final _fence = RegExp(r'```([A-Za-z0-9_+#.-]*)\s*\n(.*?)```', dotAll: true);

/// Ekstrak artifact dari teks jawaban di sisi aplikasi (tanpa menunggu backend).
List<Artifact> extractArtifactsLocal(String text) {
  final out = <Artifact>[];
  var i = 0;
  for (final m in _fence.allMatches(text)) {
    final lang = (m.group(1) ?? '').trim().toLowerCase();
    final code = (m.group(2) ?? '').trimRight();
    if (code.trim().isEmpty) continue;
    final lines = '\n'.allMatches(code).length + 1;
    var kind = 'code';
    if (['html', 'htm', 'svg'].contains(lang)) {
      kind = 'html';
    } else if (['mermaid', 'mmd'].contains(lang)) {
      kind = 'mermaid';
    } else if (['markdown', 'md'].contains(lang)) {
      kind = 'markdown';
    } else if (lines < 8 && ['', 'text', 'txt'].contains(lang)) {
      continue;
    }
    out.add(Artifact(
      id: 'a$i-${code.hashCode.abs()}',
      lang: lang.isEmpty ? 'text' : lang,
      kind: kind,
      title: _title(lang, code, i),
      code: code,
      lines: lines,
      chars: code.length,
      previewable: kind == 'html' || kind == 'mermaid',
    ));
    i++;
  }
  return out;
}

String _title(String lang, String code, int idx) {
  final first = code.trim().split('\n').first;
  if (['html', 'htm'].contains(lang)) {
    final m = RegExp(r'<title>(.*?)</title>', caseSensitive: false, dotAll: true)
        .firstMatch(code);
    if (m != null) return m.group(1)!.trim();
    return 'Halaman HTML';
  }
  if (['mermaid', 'mmd'].contains(lang)) {
    final head = first.trim().split(RegExp(r'\s+')).first;
    return head.isEmpty ? 'Diagram Mermaid' : 'Diagram $head';
  }
  if (lang == 'python' || lang == 'py') {
    final m = RegExp(r'^\s*def\s+(\w+)', multiLine: true).firstMatch(code);
    if (m != null) return '${m.group(1)}.py';
  }
  if (['js', 'javascript', 'ts', 'typescript'].contains(lang)) {
    final m = RegExp(r'function\s+(\w+)').firstMatch(code);
    if (m != null) return '${m.group(1)}.$lang';
  }
  return 'Artifact ${idx + 1} (${lang.isEmpty ? 'kode' : lang})';
}

/// Kartu ringkas artifact di dalam percakapan (ketuk → buka Canvas).
class ArtifactCard extends StatelessWidget {
  const ArtifactCard({super.key, required this.artifact, required this.onOpen});

  final Artifact artifact;
  final VoidCallback onOpen;

  IconData get _icon => switch (artifact.kind) {
        'html' => Icons.language_rounded,
        'mermaid' => Icons.account_tree_outlined,
        'markdown' => Icons.description_outlined,
        _ => Icons.code_rounded,
      };

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onOpen,
      borderRadius: Ds.brSm,
      child: Container(
        key: ValueKey('artifact-card-${artifact.id}'),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Ag.panel,
          borderRadius: Ds.brSm,
          border: Border.all(color: Ag.violet.withOpacity(.35)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Ag.violet.withOpacity(.14),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Ag.violet.withOpacity(.35)),
              ),
              child: Icon(_icon, size: 18, color: Ag.violet),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(artifact.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w600, color: Ag.text)),
                  const SizedBox(height: 2),
                  Text('${artifact.lang} · ${artifact.lines} baris · ${artifact.chars} karakter',
                      style: const TextStyle(
                          fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Ag.violet.withOpacity(.18),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: Ag.violet.withOpacity(.5)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.open_in_full_rounded, size: 11, color: Ag.violet),
                const SizedBox(width: 4),
                Text(artifact.previewable ? 'Canvas' : 'Lihat',
                    style: const TextStyle(
                        fontSize: 10, fontWeight: FontWeight.w700, color: Ag.violet)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Layar Canvas: pratinjau kode/HTML/Mermaid, salin, ekspor.
class CanvasScreen extends StatelessWidget {
  const CanvasScreen({super.key, required this.artifact});
  final Artifact artifact;

  String get _htmlDoc {
    if (artifact.kind == 'html') return artifact.code;
    final esc = const HtmlEscape().convert(artifact.code);
    return '<html><body style="background:#121214;color:#E4E4E6;font-family:monospace">'
        '<pre style="white-space:pre-wrap;padding:12px">$esc</pre></body></html>';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ag.bg,
      appBar: AppBar(
        backgroundColor: Ag.bg,
        title: Text(artifact.title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: 'Salin kode',
            icon: const Icon(Icons.copy_rounded, size: 19),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: artifact.code));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Kode disalin'), duration: Duration(seconds: 1)));
              }
            },
          ),
          IconButton(
            tooltip: 'Ekspor HTML',
            icon: const Icon(Icons.ios_share_rounded, size: 19),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _htmlDoc));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('HTML disalin (siap disimpan)'),
                        duration: Duration(seconds: 2)));
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: Ag.panel,
            child: Text(
              '${artifact.lang} · ${artifact.lines} baris · ${artifact.chars} karakter',
              style: const TextStyle(fontFamily: Ag.mono, fontSize: 10.5, color: Ag.dimmer),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: SelectableText(
                artifact.code,
                key: const ValueKey('canvas-code'),
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 12, height: 1.55, color: Ag.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lembar daftar artifact satu sesi (dibuka dari tombol Canvas di chat).
class ArtifactSheet extends StatelessWidget {
  const ArtifactSheet({super.key, required this.artifacts});
  final List<Artifact> artifacts;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, ctl) => ListView(
        controller: ctl,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Row(children: [
            const Icon(Icons.auto_awesome_mosaic_rounded, size: 18, color: Ag.violet),
            const SizedBox(width: 8),
            const Text('Canvas / Artifacts',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${artifacts.length} artifact',
                style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
          ]),
          const SizedBox(height: 12),
          if (artifacts.isEmpty)
            const Text('Belum ada blok kode di jawaban agent untuk percakapan ini.',
                style: TextStyle(fontSize: 12, color: Ag.dimmer))
          else
            ...artifacts.map((a) => ArtifactCard(
                  artifact: a,
                  onOpen: () {
                    Navigator.pop(context);
                    Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => CanvasScreen(artifact: a)));
                  },
                )),
        ],
      ),
    );
  }
}
