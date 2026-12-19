import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'theme.dart';

/// Terminal sederhana: kirim perintah ke backend, tampilkan keluaran.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key, required this.getSessionId, required this.onWorkdirChanged});
  final String Function() getSessionId;
  final void Function(String) onWorkdirChanged;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _cmd = TextEditingController();
  final _scroll = ScrollController();
  final List<_Line> _lines = [];
  bool _busy = false;
  final List<String> _history = [];
  int _histIdx = -1;

  @override
  void dispose() {
    _cmd.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _tulis(String text, {Color color = Ag.dim, bool bold = false}) {
    setState(() {
      _lines.add(_Line(text, color, bold));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _jalankan() async {
    final cmd = _cmd.text.trim();
    if (cmd.isEmpty || _busy) return;
    if (!Api.instance.cfg.isReady) {
      _tulis('Isi alamat server & token di tab Server dulu.', color: Ag.danger);
      return;
    }
    _history.insert(0, cmd);
    _histIdx = -1;
    _cmd.clear();
    setState(() => _busy = true);
    _tulis('\$ $cmd', color: Ag.sage, bold: true);
    try {
      final d = await Api.instance.post('/api/run', {
        'cmd': cmd,
        'session_id': widget.getSessionId(),
        'timeout': 90,
      });
      final out = (d['stdout'] as String? ?? '').trimRight();
      final err = (d['stderr'] as String? ?? '').trimRight();
      final code = d['exit'] ?? -1;
      if (out.isNotEmpty) _tulis(out);
      if (err.isNotEmpty) _tulis(err, color: Ag.clay);
      _tulis('— selesai (exit $code, ${d['elapsed']}s)', color: code == 0 ? Ag.sage : Ag.danger);
      final cwd = d['cwd'] as String?;
      if (cwd != null) widget.onWorkdirChanged(cwd);
    } catch (e) {
      _tulis('$e', color: Ag.danger);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF05060A),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: Ag.line),
            ),
            child: Scrollbar(
              controller: _scroll,
              child: ListView.builder(
                controller: _scroll,
                itemCount: _lines.length,
                itemBuilder: (_, i) {
                  final l = _lines[i];
                  return SelectableText(
                    l.text,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                      height: 1.5,
                      color: l.color,
                      fontWeight: l.bold ? FontWeight.w700 : FontWeight.normal,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          decoration: const BoxDecoration(
            color: Ag.bgRaised,
            border: Border(top: BorderSide(color: Ag.line)),
          ),
          child: Row(
            children: [
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Text('\$', style: TextStyle(fontFamily: 'monospace', color: Ag.sage, fontSize: 15)),
              ),
              Expanded(
                child: TextField(
                  controller: _cmd,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _jalankan(),
                  decoration: const InputDecoration(
                    hintText: 'perintah shell…',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _busy ? null : _jalankan,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: Ag.violet, borderRadius: BorderRadius.circular(6)),
                  child: _busy
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: Row(
            children: [
              const SizedBox(width: 14),
              InkWell(
                onTap: () {
                  if (_history.isEmpty) return;
                  _histIdx = (_histIdx + 1).clamp(0, _history.length - 1);
                  _cmd.text = _history[_histIdx];
                  _cmd.selection = TextSelection.collapsed(offset: _cmd.text.length);
                },
                child: const Row(
                  children: [
                    Icon(Icons.history_rounded, size: 14, color: Ag.dimmer),
                    SizedBox(width: 5),
                    Text('riwayat', style: TextStyle(fontSize: 11, color: Ag.dimmer)),
                  ],
                ),
              ),
              const Spacer(),
              InkWell(
                onTap: () => setState(_lines.clear),
                child: const Row(
                  children: [
                    Icon(Icons.delete_sweep_outlined, size: 14, color: Ag.dimmer),
                    SizedBox(width: 5),
                    Text('bersihkan', style: TextStyle(fontSize: 11, color: Ag.dimmer)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: _lines.map((l) => l.text).join('\n')));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('Keluaran disalin')));
                },
                child: const Row(
                  children: [
                    Icon(Icons.copy_rounded, size: 14, color: Ag.dimmer),
                    SizedBox(width: 5),
                    Text('salin', style: TextStyle(fontSize: 11, color: Ag.dimmer)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
            ],
          ),
        ),
      ],
    );
  }
}

class _Line {
  _Line(this.text, this.color, this.bold);
  final String text;
  final Color color;
  final bool bold;
}
