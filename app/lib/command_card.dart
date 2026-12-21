import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';
import 'models.dart';
import 'theme.dart';
import 'tool_output_view.dart';

/// Kartu perintah bergaya Claude Code.
///
/// Anatomi (meniru tampilan Claude saat menjalankan perintah):
///   ⏺ Bash(ls -la /root)
///     ⎿  total 12
///        drwxr-xr-x 2 root root 4096 .
///
/// * `⏺` penanda status (berdenyut saat berjalan, redup saat selesai).
/// * Nama tool berwarna sesuai status, argumen di dalam kurung dengan
///   penyorotan ringan: path cyan, string hijau, angka amber.
/// * Keluaran memakai garis siku `⎿` dengan indentasi 4 spasi, gaya mono.
/// * Diff untuk write_file/edit_file: baris `+` hijau, `-` merah.
/// * Baris aksi halus (salin / lihat) muncul saat diketuk.
class CommandCard extends StatefulWidget {
  const CommandCard({super.key, required this.bubble, this.defaultOpen = false});

  final Bubble bubble;
  final bool defaultOpen;

  @override
  State<CommandCard> createState() => _CommandCardState();
}

class _CommandCardState extends State<CommandCard> {
  late bool _open = widget.defaultOpen;
  bool _copied = false;

  Bubble get _b => widget.bubble;

  Color get _tone {
    if (_b.pending) return Ag.clay;
    return _b.ok ? Ag.sage : Ag.danger;
  }

  Future<void> _copy() async {
    final out = _b.pending ? '' : _b.output;
    if (out.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: out));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    final hasOut = b.output.isNotEmpty;
    final diff = b.diffPreview;
    final tone = _tone;
    final argumen = b.argsPreview;

    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 31),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---------------------------------------------------- baris perintah
          InkWell(
            onTap: (hasOut || diff.isNotEmpty)
                ? () => setState(() => _open = !_open)
                : null,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Bullet(pending: b.pending, tone: tone),
                const SizedBox(width: 7),
                Expanded(
                  child: RichText(
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: const TextStyle(
                        fontFamily: Ag.mono,
                        fontSize: 12,
                        height: 1.5,
                        color: Ag.text,
                      ),
                      children: [
                        TextSpan(
                          text: b.tool.isEmpty ? 'Tool' : b.tool,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: tone,
                          ),
                        ),
                        const TextSpan(
                          text: '(',
                          style: TextStyle(color: Ag.dimmer),
                        ),
                        ..._argSpans(argumen),
                        const TextSpan(
                          text: ')',
                          style: TextStyle(color: Ag.dimmer),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ---------------------------------------------------- keluaran
          if (_open && (hasOut || diff.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (diff.isNotEmpty && !hasOut)
                    _DiffBlock(lines: diff)
                  else if (hasOut)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '⎿',
                          style: TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 12,
                            height: 1.45,
                            color: Ag.dimmer,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ToolOutputView(text: b.output, ok: b.ok),
                        ),
                      ],
                    ),
                ],
              ),
            ),

          // ---------------------------------------------------- aksi halus
          if (hasOut || diff.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 17),
              child: Row(
                children: [
                  _MiniBtn(
                    icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                    label: _copied ? 'tersalin' : 'salin',
                    onTap: _copy,
                  ),
                  const SizedBox(width: 2),
                  _MiniBtn(
                    icon: _open ? Icons.expand_less : Icons.expand_more,
                    label: _open ? 'tutup' : 'lihat',
                    onTap: () => setState(() => _open = !_open),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Argumen di dalam kurung: path cyan, kutip hijau, angka amber.
  List<TextSpan> _argSpans(String src) {
    if (src.isEmpty) return const [];
    final spans = <TextSpan>[];
    final parts = src.split(RegExp("('[^']*'|\"[^\"]*\")"));
    final pathRe = RegExp(r'(\/[\w\-.@]+)+');

    for (final part in parts) {
      if (part.isEmpty) continue;
      final quoted = (part.startsWith("'") && part.endsWith("'")) ||
          (part.startsWith('"') && part.endsWith('"'));
      if (quoted) {
        spans.add(TextSpan(text: part, style: const TextStyle(color: Ag.sage)));
        continue;
      }
      var idx = 0;
      for (final m in pathRe.allMatches(part)) {
        if (m.start > idx) {
          spans.add(TextSpan(text: part.substring(idx, m.start)));
        }
        spans.add(TextSpan(
          text: m.group(0),
          style: const TextStyle(color: Ag.cyan),
        ));
        idx = m.end;
      }
      if (idx < part.length) {
        final rest = part.substring(idx);
        if (RegExp(r'^\s*[\d\s.,-]+$').hasMatch(rest) &&
            RegExp(r'\d').hasMatch(rest)) {
          spans.add(TextSpan(
              text: rest, style: const TextStyle(color: Ag.clay)));
        } else {
          spans.add(TextSpan(text: rest));
        }
      }
    }
    return spans;
  }
}

/// Penanda `⏺` — berdenyut halus saat berjalan.
class _Bullet extends StatefulWidget {
  const _Bullet({required this.pending, required this.tone});
  final bool pending;
  final Color tone;

  @override
  State<_Bullet> createState() => _BulletState();
}

class _BulletState extends State<_Bullet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.pending) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _Bullet old) {
    super.didUpdateWidget(old);
    if (widget.pending && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.pending && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final op = widget.pending ? 0.45 + _c.value * 0.55 : 1.0;
        return Opacity(
          opacity: op,
          child: Text(
            '⏺',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: widget.tone,
            ),
          ),
        );
      },
    );
  }
}

/// Blok diff mirip Claude Code: baris `+` hijau, `-` merah.
class _DiffBlock extends StatelessWidget {
  const _DiffBlock({required this.lines});
  final List<DiffLine> lines;

  @override
  Widget build(BuildContext context) {
    final shown = lines.take(60).toList();
    return Container(
      decoration: BoxDecoration(
        color: Ag.bg,
        borderRadius: Ds.brSm,
        border: Border.all(color: Ag.line),
      ),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final l in shown)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              color: (l.kind == DiffKind.add ? Ag.sage : Ag.danger)
                  .withOpacity(.10),
              child: Text(
                '${l.kind == DiffKind.add ? '+' : '-'} ${l.text}',
                style: TextStyle(
                  fontFamily: Ag.mono,
                  fontSize: 10.5,
                  height: 1.4,
                  color: l.kind == DiffKind.add ? Ag.sage : Ag.danger,
                ),
              ),
            ),
          if (lines.length > shown.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Text(
                '+${lines.length - shown.length} baris lagi',
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      borderRadius: Ds.brSm,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: Ag.dimmer),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 10, color: Ag.dimmer)),
          ],
        ),
      ),
    );
  }
}
