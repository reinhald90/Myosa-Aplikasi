import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'myosa_android_bridge.dart';
import 'theme.dart';

/// Kolom output perintah: rapi, bisa digulir, dengan tombol Salin & Bagikan.
///
/// Bagikan memakai share sheet Android lewat jembatan native (`share`),
/// jadi benar-benar mengirim ke aplikasi lain, bukan tombol hiasan.
class ToolOutputView extends StatefulWidget {
  const ToolOutputView({
    super.key,
    required this.text,
    this.ok = true,
    this.maxHeight = 280,
    this.initiallyExpanded = true,
    this.tokensIn = 0,
    this.tokensOut = 0,
  });

  final String text;
  final bool ok;
  final double maxHeight;
  final bool initiallyExpanded;

  /// Token giliran terakhir (v8.4.0): tampil di baris bawah output,
  /// dekat tombol Salin/Bagikan. 0 = tidak ditampilkan.
  final int tokensIn;
  final int tokensOut;

  @override
  State<ToolOutputView> createState() => _ToolOutputViewState();
}

class _ToolOutputViewState extends State<ToolOutputView> {
  late bool _expanded = widget.initiallyExpanded;
  bool _copied = false;

  List<String> get _lines => widget.text.split('\n');

  int get _tokensTotal => widget.tokensIn + widget.tokensOut;

  String _fmt(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(2)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Output disalin'),
      duration: Duration(milliseconds: 1100),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (mounted) setState(() => _copied = false);
  }

  Future<void> _share() async {
    final r = await MyosaAndroidBridge.instance.share(widget.text);
    if (!mounted) return;
    if (!r.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tidak bisa membagikan: ${r.error ?? 'gagal'}')),
      );
    }
  }

  /// Warna per baris: baris ERROR/DITOLAK diberi warna bahaya, judul `---`
  /// dan baris `== ... ==` ditebalkan sebagai pemisah bagian.
  Widget _line(String s, int i) {
    final isErr = RegExp(r'^(ERROR|DITOLAK|Traceback|FAIL)', caseSensitive: false)
        .hasMatch(s.trimLeft());
    final isHead = s.startsWith('==') || s.startsWith('---') || s.startsWith('###');
    return Text(
      s,
      style: TextStyle(
        fontFamily: Ag.mono,
        fontSize: 10.8,
        height: 1.5,
        color: isErr ? Ag.danger : (isHead ? Ag.text : Ag.dim),
        fontWeight: isHead ? FontWeight.w600 : FontWeight.w400,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final shown = _expanded ? lines : lines.take(6).toList();
    final hidden = lines.length - shown.length;

    return Container(
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---- baris judul + aksi
          Container(
            padding: const EdgeInsets.fromLTRB(9, 4, 4, 4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Ag.line)),
            ),
            child: Row(
              children: [
                Icon(
                  widget.ok ? Icons.terminal : Icons.error_outline,
                  size: 12,
                  color: widget.ok ? Ag.dimmer : Ag.danger,
                ),
                const SizedBox(width: 6),
                Text(
                  'output · ${lines.length} baris',
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer),
                ),
                const Spacer(),
                _iconBtn(
                  icon: _copied ? Icons.check_rounded : Icons.copy_rounded,
                  tip: 'Salin output',
                  color: _copied ? Ag.sage : Ag.dim,
                  onTap: _copy,
                ),
                _iconBtn(
                  icon: Icons.ios_share_rounded,
                  tip: 'Bagikan output',
                  onTap: _share,
                ),
                if (lines.length > 6)
                  _iconBtn(
                    icon: _expanded ? Icons.unfold_less : Icons.unfold_more,
                    tip: _expanded ? 'Ringkas' : 'Tampilkan semua',
                    onTap: () => setState(() => _expanded = !_expanded),
                  ),
              ],
            ),
          ),
          // ---- baris token (v8.4.0)
          if (_tokensTotal > 0)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Ag.line)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.toll_outlined, size: 11, color: Ag.dimmer),
                  const SizedBox(width: 5),
                  Text(
                    'token ${_fmt(_tokensTotal)} · masuk ${_fmt(widget.tokensIn)} · '
                    'keluar ${_fmt(widget.tokensOut)}',
                    key: const ValueKey('tool-output-tokens'),
                    style: const TextStyle(
                        fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer),
                  ),
                ],
              ),
            ),
          // ---- isi
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (int i = 0; i < shown.length; i++) _line(shown[i], i),
                  if (hidden > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: InkWell(
                        onTap: () => setState(() => _expanded = true),
                        child: Text('+ $hidden baris lagi — ketuk untuk buka',
                            style: const TextStyle(
                                fontSize: 10, color: Ag.violet)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconBtn({
    required IconData icon,
    required String tip,
    required VoidCallback onTap,
    Color color = Ag.dim,
  }) =>
      Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: 14, color: color),
          ),
        ),
      );
}
