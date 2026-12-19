import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat_controller.dart';
import 'markdown_view.dart';
import 'models.dart';
import 'theme.dart';

/// Layar chat utama: workspace percakapan ala Hermes.
///
/// Struktur: header tipis (logo + judul + status) → daftar pesan → composer.
/// Tidak ada panel dashboard di sini; semua alat ada di drawer.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.controller,
    required this.onOpenDrawer,
    this.onSessionChanged,
    this.activeSessionId = 'default',
  });

  final ChatController controller;
  final VoidCallback onOpenDrawer;
  final VoidCallback? onSessionChanged;
  final String activeSessionId;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _autoScroll = true;
  bool _showJump = false;
  String _title = 'Percakapan baru';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onState);
    _scroll.addListener(_onScroll);
    _loadTitle();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onState);
    _scroll.removeListener(_onScroll);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadTitle() async {
    try {
      final r = await Api.instance.get(
          '/api/sessions/${Uri.encodeComponent(widget.activeSessionId)}');
      if (!mounted) return;
      setState(() => _title = (r['title'] ?? 'Percakapan baru').toString());
    } catch (_) {
      // sesi baru / belum tersimpan: biarkan judul bawaan
    }
  }

  void _onState() {
    if (!mounted) return;
    setState(() {});
    if (_autoScroll) _jumpToBottom();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atBottom =
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 90;
    if (atBottom != _autoScroll) setState(() => _autoScroll = atBottom);
    final show = !atBottom;
    if (show != _showJump) setState(() => _showJump = show);
  }

  void _jumpToBottom({bool animate = false}) {
    if (!_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (animate) {
        _scroll.animateTo(target,
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  void _send() {
    final t = _input.text;
    if (t.trim().isEmpty) return;
    widget.controller.send(t);
    _input.clear();
    setState(() {});
    _autoScroll = true;
    _jumpToBottom(animate: true);
    if (_title == 'Percakapan baru') {
      setState(() => _title =
          t.trim().length > 60 ? '${t.trim().substring(0, 60)}…' : t.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final bubbles = c.bubbles;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          _Header(
            title: _title,
            online: c.state == ConnState.online,
            busy: c.busy,
            status: c.statusText,
            onMenu: widget.onOpenDrawer,
            onNew: () => widget.onSessionChanged?.call(),
          ),
          Expanded(
            child: Stack(
              children: [
                bubbles.isEmpty
                    ? _EmptyChat(onPick: (t) {
                        _input.text = t;
                        _send();
                      })
                    : ListView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
                        itemCount: bubbles.length,
                        itemBuilder: (_, i) => _MessageRow(
                          bubble: bubbles[i],
                          controller: c,
                        ),
                      ),
                if (_showJump)
                  Positioned(
                    right: 14,
                    bottom: 12,
                    child: InkWell(
                      onTap: () {
                        setState(() => _autoScroll = true);
                        _jumpToBottom(animate: true);
                      },
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Ag.panelHi,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Ag.lineHi),
                        ),
                        child: const Icon(Icons.arrow_downward, size: 16, color: Ag.dim),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          _Composer(
            controller: _input,
            chat: c,
            busy: c.busy,
            online: c.state == ConnState.online,
            onSend: _send,
            onStop: c.stop,
            onAttach: () => _snack('Lampiran: pilih berkas dari tab FILES lalu kirim path-nya'),
          ),
        ],
      ),
    );
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }
}

/// Header minimal: hamburger, logo, judul percakapan, status agent.
class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.online,
    required this.busy,
    required this.status,
    required this.onMenu,
    required this.onNew,
  });

  final String title;
  final bool online;
  final bool busy;
  final String status;
  final VoidCallback onMenu;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(bottom: BorderSide(color: Ag.line)),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: 'Menu',
            child: IconButton(
              onPressed: onMenu,
              icon: const Icon(Icons.menu, size: 20),
              color: Ag.dim,
              tooltip: 'Menu',
              splashRadius: 18,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            ),
          ),          Image.asset('assets/img/myosa_logo.png',
              width: 20, filterQuality: FilterQuality.medium),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600, color: Ag.text),
                ),
                Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: online ? Ag.sage : Ag.danger,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        busy ? 'Myosa is thinking…' : (online ? 'online' : status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontFamily: Ag.mono,
                            fontSize: 9.5,
                            color: busy ? Ag.violet : Ag.dimmer),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onNew,
            icon: const Icon(Icons.add_comment_outlined, size: 18),
            color: Ag.dim,
            tooltip: 'Chat baru',
            splashRadius: 18,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
        ],
      ),
    );
  }
}

/// Layar kosong: logo resmi, sapaan singkat, dan saran perintah.
class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.onPick});
  final void Function(String) onPick;

  static const _saran = [
    'Lihat isi folder /root lalu ringkas 5 file terbaru',
    'Cek kesehatan server: disk, memori, layanan',
    'Cari file yang mengandung kata "myosa" di /root',
    'Baca catatan terakhir dan rangkum',
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 40, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Column(
              children: [
                Image.asset('assets/img/myosa_logo.png',
                    width: 96, filterQuality: FilterQuality.high),
                const SizedBox(height: 14),
                const Text('Myosa Agent',
                    style: TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600, color: Ag.text)),
                const SizedBox(height: 4),
                const Text('Agent AI di servermu. Tanya apa saja.',
                    style: TextStyle(fontSize: 12.5, color: Ag.dimmer)),
              ],
            ),
          ),
          const SizedBox(height: 30),
          const SectionLabel('mulai cepat'),
          ..._saran.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  onTap: () => onPick(s),
                  child: Row(
                    children: [
                      const Icon(Icons.chevron_right, size: 15, color: Ag.dimmer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(s,
                            style: const TextStyle(
                                color: Ag.text, fontSize: 12.5, height: 1.4)),
                      ),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );
  }
}

/// Satu baris pesan: user rata kanan, agent rata kiri dengan avatar logo.
class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.bubble, required this.controller});
  final Bubble bubble;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    switch (bubble.kind) {
      case BubbleKind.user:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(bottom: 14, left: 44),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: Ag.panelHi,
              borderRadius: BorderRadius.circular(6),
              border: const Border(left: BorderSide(color: Ag.violet, width: 2)),
            ),
            child: Text(bubble.text,
                style: const TextStyle(fontSize: 13.5, height: 1.5, color: Ag.text)),
          ),
        );

      case BubbleKind.agent:
        return Padding(
          padding: const EdgeInsets.only(bottom: 16, right: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(top: 2, right: 9),
                alignment: Alignment.center,
                child: Image.asset('assets/img/myosa_logo.png',
                    width: 18, filterQuality: FilterQuality.medium),
              ),
              Expanded(
                child: bubble.text.isEmpty
                    ? const _ThinkingDots()
                    : MarkdownView(bubble.text),
              ),
            ],
          ),
        );

      case BubbleKind.tool:
        return _ToolRow(bubble: bubble);

      case BubbleKind.approval:
        return _ApprovalCard(bubble: bubble, controller: controller);

      case BubbleKind.error:
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Ag.danger.withOpacity(.09),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Ag.danger.withOpacity(.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline, size: 16, color: Ag.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(bubble.text,
                    style: const TextStyle(fontSize: 12.5, color: Ag.danger, height: 1.4)),
              ),
            ],
          ),
        );

      case BubbleKind.notice:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Center(
            child: Text(bubble.text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
          ),
        );
    }
  }
}

/// Indikator "Myosa is thinking" yang hidup selama agent bekerja.
class _ThinkingDots extends StatefulWidget {
  const _ThinkingDots();
  @override
  State<_ThinkingDots> createState() => _ThinkingDotsState();
}

class _ThinkingDotsState extends State<_ThinkingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();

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
        final n = (_c.value * 3).floor() % 3 + 1;
        return Row(
          children: [
            const Text('Myosa is thinking',
                style: TextStyle(fontSize: 12, color: Ag.dimmer)),
            const SizedBox(width: 4),
            Text('.' * n, style: const TextStyle(fontSize: 12, color: Ag.violet)),
          ],
        );
      },
    );
  }
}

/// Baris eksekusi tool: ringkas, bisa dibuka untuk melihat keluaran.
class _ToolRow extends StatefulWidget {
  const _ToolRow({required this.bubble});
  final Bubble bubble;

  @override
  State<_ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<_ToolRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.bubble;
    final color = Ag.riskColor(b.risk);
    final has = b.output.isNotEmpty;
    final state = b.pending
        ? 'menjalankan'
        : (b.ok ? 'selesai' : 'gagal');

    return Container(
      margin: const EdgeInsets.only(bottom: 10, left: 31),
      decoration: BoxDecoration(
        color: Ag.bgRaised,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(5),
            onTap: has ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    b.pending
                        ? Icons.sync
                        : (b.ok ? Icons.check_circle_outline : Icons.block),
                    size: 13,
                    color: b.pending ? Ag.clay : (b.ok ? Ag.sage : Ag.danger),
                  ),
                  const SizedBox(width: 7),
                  Text(b.tool,
                      style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Ag.dim)),
                  const SizedBox(width: 6),
                  Text(state,
                      style: TextStyle(fontFamily: Ag.mono, fontSize: 9.5, color: color)),
                  const Spacer(),
                  if (b.argsPreview.isNotEmpty)
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: b.argsPreview));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Argumen disalin'),
                              duration: Duration(milliseconds: 900)),
                        );
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.copy_rounded, size: 12, color: Ag.dimmer),
                      ),
                    ),
                  if (has)
                    Icon(_open ? Icons.expand_less : Icons.expand_more,
                        size: 15, color: Ag.dimmer),
                ],
              ),
            ),
          ),
          if (_open && has)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Ag.field,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Ag.line),
                ),
                child: Text(b.output,
                    style: const TextStyle(
                        fontFamily: Ag.mono, fontSize: 10.5, height: 1.45, color: Ag.dim)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kartu izin: tampilkan tool, argumen, dan tombol tolak/izinkan.
class _ApprovalCard extends StatefulWidget {
  const _ApprovalCard({required this.bubble, required this.controller});
  final Bubble bubble;
  final ChatController controller;

  @override
  State<_ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<_ApprovalCard> {
  bool _diffOpen = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.bubble;
    final color = Ag.riskColor(b.risk);

    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 31),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Ag.panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(b.pending ? Icons.shield_outlined : Icons.check_circle_outline,
                  size: 15, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  b.pending ? 'Butuh izin: ${b.tool}' : b.text,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
                ),
              ),
              Tag(b.risk.toUpperCase(), color: color),
            ],
          ),
          if (b.argsPreview.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: Ag.field,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Ag.line),
              ),
              child: Text(b.argsPreview,
                  maxLines: _diffOpen ? 40 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 11, color: Ag.text, height: 1.45)),
            ),
            InkWell(
              onTap: () => setState(() => _diffOpen = !_diffOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(_diffOpen ? 'Sembunyikan' : 'Lihat semua argumen',
                    style: const TextStyle(fontSize: 10.5, color: Ag.dimmer)),
              ),
            ),
          ],
          if (b.pending) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SolidButton(
                    label: 'Tolak',
                    tone: BtnTone.ghost,
                    onPressed: () =>
                        widget.controller.approve(b.approvalId, false),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: SolidButton(
                    label: 'Izinkan',
                    icon: Icons.check,
                    onPressed: () =>
                        widget.controller.approve(b.approvalId, true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            InkWell(
              onTap: () => widget.controller.approve(b.approvalId, true, always: true),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 3),
                child: Text('Selalu izinkan tool ini',
                    style: TextStyle(fontSize: 10.5, color: Ag.dimmer)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Composer: multiline, tombol lampiran, kirim/stop.
class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.chat,
    required this.busy,
    required this.online,
    required this.onSend,
    required this.onStop,
    required this.onAttach,
  });

  final TextEditingController controller;
  final ChatController chat;
  final bool busy;
  final bool online;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onAttach;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_watch);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_watch);
    super.dispose();
  }

  void _watch() {
    final has = widget.controller.text.trim().isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(10, 8, 10, 8 + pad * 0),
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(top: BorderSide(color: Ag.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            onPressed: widget.onAttach,
            icon: const Icon(Icons.attach_file, size: 19),
            color: Ag.dimmer,
            tooltip: 'Lampiran',
            splashRadius: 18,
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
          ),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(maxHeight: 170),
              decoration: BoxDecoration(
                color: Ag.field,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Ag.line),
              ),
              child: TextField(
                controller: widget.controller,
                minLines: 1,
                maxLines: 8,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.newline,
                style: const TextStyle(fontSize: 13.5, height: 1.45),
                decoration: const InputDecoration(
                  hintText: 'Tanya Myosa…',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (widget.busy)
            _SendBtn(icon: Icons.stop, danger: true, onTap: widget.onStop)
          else
            _SendBtn(
              icon: Icons.arrow_upward,
              enabled: _hasText && widget.online,
              onTap: _hasText && widget.online ? widget.onSend : null,
            ),
        ],
      ),
    );
  }
}

class _SendBtn extends StatelessWidget {
  const _SendBtn({
    required this.icon,
    this.onTap,
    this.enabled = true,
    this.danger = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final bool enabled;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 140),
        opacity: on ? 1 : .35,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: danger ? Ag.danger : (on ? Ag.violet : Ag.panel),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: on ? Colors.transparent : Ag.line),
          ),
          child: Icon(icon, size: 18, color: on ? Colors.white : Ag.dim),
        ),
      ),
    );
  }
}
