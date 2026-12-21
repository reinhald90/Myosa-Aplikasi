import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';
import 'models.dart';
import 'theme.dart';
import 'tool_output_view.dart';

/// Kartu perintah bergaya terminal Claude Code.
///
/// Struktur: baris prompt `❯` + nama tool mono tebal, argumen sebagai baris
/// perintah dengan penyorotan ringan (path, angka, tanda kutip), status pil,
/// lalu keluaran dalam blok bergaris kiri yang bisa dibuka/tutup.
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

  String get _label {
    if (_b.pending) return 'berjalan';
    return _b.ok ? 'selesai' : 'gagal';
  }

  Future<void> _copy() async {
    final sel = _b.pending ? '' : _b.output;
    if (sel.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: sel));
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

    return Container(
      margin: const EdgeInsets.only(bottom: 10, left: 31),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: Ds.brMd,
        border: Border.all(color: tone.withOpacity(.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---------------------------------------------------- baris perintah
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Ds.rMd)),
            onTap: (hasOut || diff.isNotEmpty)
                ? () => setState(() => _open = !_open)
                : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // caret ala terminal
                      Text('❯',
                          style: TextStyle(
                              fontFamily: Ag.mono,
                              fontSize: 13,
                              height: 1,
                              fontWeight: FontWeight.w700,
                              color: tone)),
                      const SizedBox(width: 7),
                      Flexible(
                        child: _HighlightedCommand(
                          tool: b.tool,
                          text: b.argsPreview,
                          tone: tone,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _StatusDot(pending: b.pending, tone: tone, label: _label),
                    ],
                  ),
                  if (b.argsPreview.isNotEmpty && b.tool == 'bash')
                    const SizedBox(height: 0),
                ],
              ),
            ),
          ),

          // ---------------------------------------------------- keluaran
          AnimatedSize(
            duration: Ds.base,
            curve: Ds.ease,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(11, 0, 11, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(color: tone.withOpacity(.18), height: 12),
                        if (diff.isNotEmpty && b.output.isEmpty)
                          _DiffBlock(lines: diff)
                        else if (hasOut)
                          ToolOutputView(text: b.output, ok: b.ok),
                      ],
                    ),
                  ),
          ),

          // ---------------------------------------------------- aksi
          if (hasOut)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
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
}

/// Nama tool + argumen dengan penyorotan ringan (path, angka, string).
class _HighlightedCommand extends StatelessWidget {
  const _HighlightedCommand({
    required this.tool,
    required this.text,
    required this.tone,
  });

  final String tool;
  final String text;
  final Color tone;

  static final _pathRe = RegExp(r'(\/[\w\-.@]+)+');

  List<TextSpan> _spans(String src) {
    final spans = <TextSpan>[];
    // Pecah berdasarkan kutip lalu soroti path/angka di bagian non-kutip.
    final parts = src.split(RegExp("('[^']*'|\"[^\"]*\")"));
    for (final part in parts) {
      if (part.isEmpty) continue;
      final quoted = (part.startsWith("'") && part.endsWith("'")) ||
          (part.startsWith('"') && part.endsWith('"'));
      if (quoted) {
        spans.add(TextSpan(
          text: part,
          style: const TextStyle(color: Ag.sage),
        ));
        continue;
      }
      var idx = 0;
      for (final m in _pathRe.allMatches(part)) {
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
        if (RegExp(r'^\s*[\d\s]+$').hasMatch(rest)) {
          spans.add(TextSpan(
            text: rest,
            style: const TextStyle(color: Ag.clay),
          ));
        } else {
          spans.add(TextSpan(text: rest));
        }
      }
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return RichText(
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: const TextStyle(
          fontFamily: Ag.mono,
          fontSize: 11.5,
          height: 1.45,
          color: Ag.text,
        ),
        children: [
          TextSpan(
            text: tool,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
          if (text.isNotEmpty) ...[
            const TextSpan(
              text: '  ',
              style: TextStyle(color: Ag.dimmer),
            ),
            ..._spans(text),
          ],
        ],
      ),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({
    required this.pending,
    required this.tone,
    required this.label,
  });

  final bool pending;
  final Color tone;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tone.withOpacity(.12),
        borderRadius: Ds.brPill,
        border: Border.all(color: tone.withOpacity(.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pending)
            SizedBox(
              width: 7,
              height: 7,
              child: CircularProgressIndicator(strokeWidth: 1.4, color: tone),
            )
          else
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
            ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
                fontFamily: Ag.mono,
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: tone),
          ),
        ],
      ),
    );
  }
}

/// Blok diff mirip Claude Code: baris `+` hijau, `-` merah, garis kiri.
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
                  color: l.kind == DiffKind.add
                      ? Ag.sage
                      : Ag.danger,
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
            Text(label,
                style: const TextStyle(fontSize: 10, color: Ag.dimmer)),
          ],
        ),
      ),
    );
  }
}
