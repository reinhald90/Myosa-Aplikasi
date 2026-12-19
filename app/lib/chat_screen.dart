import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat_controller.dart';
import 'models.dart';
import 'theme.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.controller, this.onSessionChanged});
  final ChatController controller;
  final VoidCallback? onSessionChanged;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _autoScroll = true;
  bool _showJump = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    _scroll.removeListener(_onScroll);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final nearBottom = _scroll.position.maxScrollExtent - _scroll.offset < 80;
    if (nearBottom != _autoScroll) setState(() => _autoScroll = nearBottom);
    final show = !nearBottom;
    if (show != _showJump) setState(() => _showJump = show);
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    if (_autoScroll) _jumpToBottom(animate: true);
  }

  void _jumpToBottom({bool animate = false}) {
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
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final bubbles = c.bubbles;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          _StatusStrip(controller: c),
          Expanded(
            child: Stack(
              children: [
                bubbles.isEmpty
                    ? _EmptyState(onPick: (t) {
                        _input.text = t;
                        _send();
                      })
                    : ListView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                        itemCount: bubbles.length,
                        itemBuilder: (_, i) => _BubbleView(
                          bubble: bubbles[i],
                          controller: c,
                        ),
                      ),
                if (_showJump)
                  Positioned(
                    right: 14,
                    bottom: 12,
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _autoScroll = true);
                        _jumpToBottom(animate: true);
                      },
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: Ag.panelHi,
                          shape: BoxShape.circle,
                          border: Border.all(color: Ag.lineHi),
                          boxShadow: Ag.glow(Colors.black, blur: 14, y: 4),
                        ),
                        child: const Icon(Icons.arrow_downward_rounded,
                            size: 18, color: Ag.dim),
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
            onSessionChanged: widget.onSessionChanged,
          ),
        ],
      ),
    );
  }
}

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({required this.controller});
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final color = switch (c.state) {
      ConnState.online => Ag.sage,
      ConnState.connecting => Ag.clay,
      ConnState.offline => Ag.danger,
      ConnState.error => Ag.danger,
      ConnState.idle => Ag.dimmer,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: color.withOpacity(.7), blurRadius: 8)],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            c.statusText,
            style: const TextStyle(color: Ag.dim, fontSize: 11.5, letterSpacing: .2),
          ),
          if (c.workdir.isNotEmpty) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                c.workdir,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Ag.dimmer,
                  fontSize: 11,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
          const Spacer(),
          if (c.busy)
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.8, color: Ag.violet),
            ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onPick});
  final void Function(String) onPick;

  static const _saran = [
    'Lihat isi folder /root lalu ringkas 5 file terbaru',
    'Cek penggunaan disk dan memori server ini',
    'Cari file yang mengandung kata "myosa" di /root',
    'Buat folder /root/catatan dan tulis file ide.md',
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          ShaderMask(
            shaderCallback: (r) => Ag.grad.createShader(r),
            child: const Text(
              'Antigravity',
              style: TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Asisten agent di servermu. Perintah berbahaya selalu minta izin dulu.',
            style: TextStyle(color: Ag.dim, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 22),
          const SectionLabel('mulai cepat'),
          ..._saran.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  onTap: () => onPick(s),
                  child: Row(
                    children: [
                      const Icon(Icons.north_east_rounded, size: 15, color: Ag.cyan),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s,
                          style: const TextStyle(color: Ag.text, fontSize: 13, height: 1.4),
                        ),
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

class _BubbleView extends StatelessWidget {
  const _BubbleView({required this.bubble, required this.controller});
  final Bubble bubble;
  final ChatController controller;

  @override
  Widget build(BuildContext context) {
    switch (bubble.kind) {
      case BubbleKind.user:
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12, left: 40),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              gradient: Ag.gradSoft,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(4),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: Ag.violet.withOpacity(.35)),
            ),
            child: Text(bubble.text, style: const TextStyle(fontSize: 13.5, height: 1.45)),
          ),
        );

      case BubbleKind.agent:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12, right: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                margin: const EdgeInsets.only(top: 2, right: 10),
                decoration: const BoxDecoration(gradient: Ag.grad, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: const Text('M',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              Expanded(
                child: SelectableText(
                  bubble.text.isEmpty ? '…' : bubble.text,
                  style: const TextStyle(fontSize: 13.5, height: 1.6),
                ),
              ),
            ],
          ),
        );

      case BubbleKind.tool:
        return _ToolCard(bubble: bubble);

      case BubbleKind.approval:
        return _ApprovalCard(bubble: bubble, controller: controller);

      case BubbleKind.error:
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: Ag.danger.withOpacity(.09),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Ag.danger.withOpacity(.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline_rounded, size: 17, color: Ag.danger),
              const SizedBox(width: 9),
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
            child: Text(
              bubble.text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: Ag.dimmer, fontStyle: FontStyle.italic),
            ),
          ),
        );
    }
  }
}

class _ToolCard extends StatefulWidget {
  const _ToolCard({required this.bubble});
  final Bubble bubble;

  @override
  State<_ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<_ToolCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final bubble = widget.bubble;
    final color = Ag.riskColor(bubble.risk);
    final hasOut = bubble.output.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Ag.bgRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: hasOut ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(
                    bubble.pending
                        ? Icons.sync_rounded
                        : (bubble.ok ? Icons.check_circle_outline : Icons.block),
                    size: 15,
                    color: bubble.pending ? Ag.clay : (bubble.ok ? Ag.sage : Ag.danger),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    bubble.tool,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Ag.dim,
                        letterSpacing: .4,
                        fontFamily: 'monospace'),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withOpacity(.14),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(bubble.risk,
                        style: TextStyle(
                            fontSize: 9.5, color: color, fontWeight: FontWeight.w700)),
                  ),
                  const Spacer(),
                  if (bubble.argsPreview.isNotEmpty)
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: bubble.argsPreview));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Argumen disalin')),
                        );
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.copy_rounded, size: 14, color: Ag.dimmer),
                      ),
                    ),
                  if (hasOut)
                    Icon(
                      _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 17,
                      color: Ag.dimmer,
                    ),
                ],
              ),
            ),
          ),
          if (bubble.argsPreview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Ag.bg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Ag.line),
                ),
                child: Text(
                  '\$ ${bubble.argsPreview}',
                  maxLines: _open ? 40 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: 'monospace', fontSize: 11.5, color: Ag.cyan, height: 1.45),
                ),
              ),
            ),
          if (bubble.output.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                bubble.output,
                maxLines: _open ? 200 : 6,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  color: Ag.dim,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ApprovalCard extends StatefulWidget {
  const _ApprovalCard({required this.bubble, required this.controller});
  final Bubble bubble;
  final ChatController controller;

  @override
  State<_ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<_ApprovalCard> {
  bool _diffOpen = true;

  @override
  Widget build(BuildContext context) {
    final bubble = widget.bubble;
    final controller = widget.controller;
    final color = Ag.riskColor(bubble.risk);
    final diff = bubble.diffPreview;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withOpacity(.07),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withOpacity(.45), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                bubble.pending ? Icons.shield_moon_rounded : Icons.check_circle_outline,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  bubble.pending ? 'Butuh izin: ${bubble.tool}' : bubble.text,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
              Tag(bubble.risk.toUpperCase(), color: color),
            ],
          ),
          if (bubble.argsPreview.isNotEmpty) ...[
            const SizedBox(height: 9),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Ag.bg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: Ag.line),
              ),
              child: Text(
                bubble.argsPreview,
                maxLines: _diffOpen ? 40 : 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: 'monospace', fontSize: 11.5, color: Ag.text, height: 1.45),
              ),
            ),
          ],
          if (diff.isNotEmpty) ...[
            const SizedBox(height: 8),
            InkWell(
              onTap: () => setState(() => _diffOpen = !_diffOpen),
              borderRadius: BorderRadius.circular(9),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.difference_rounded, size: 14, color: Ag.dimmer),
                    const SizedBox(width: 6),
                    Text(
                      '${_diffOpen ? 'Sembunyikan' : 'Lihat'} perubahan (${diff.length} baris)',
                      style: const TextStyle(fontSize: 11, color: Ag.dimmer),
                    ),
                  ],
                ),
              ),
            ),
            if (_diffOpen)
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 220),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: Ag.bg,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: Ag.line),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: diff
                        .map((d) => Text(
                              '${d.kind == DiffKind.add ? '+' : '-'} ${d.text}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                height: 1.4,
                                color: d.kind == DiffKind.add
                                    ? const Color(0xFF7EE787)
                                    : const Color(0xFFFF9B9B),
                              ),
                            ))
                        .toList(),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 11),
          if (bubble.pending)
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => controller.approve(bubble.approvalId, false),
                    style: TextButton.styleFrom(
                      foregroundColor: Ag.danger,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                        side: BorderSide(color: Ag.danger.withOpacity(.45)),
                      ),
                    ),
                    child: const Text('Tolak',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 2,
                  child: TextButton(
                    onPressed: () => controller.approve(bubble.approvalId, true),
                    style: TextButton.styleFrom(
                      backgroundColor: color.withOpacity(.20),
                      foregroundColor: color,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11),
                        side: BorderSide(color: color.withOpacity(.55)),
                      ),
                    ),
                    child: const Text('Izinkan',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ),
                ),
              ],
            )
          else
            Text(
              bubble.text,
              style: const TextStyle(
                  fontSize: 11.5, color: Ag.dimmer, fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}

/// Papan ketik: chip model + sesi di atas, kotak input besar, kirim gradien.
class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.chat,
    required this.busy,
    required this.online,
    required this.onSend,
    required this.onStop,
    this.onSessionChanged,
  });

  final TextEditingController controller;
  final ChatController chat;
  final bool busy;
  final bool online;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback? onSessionChanged;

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

  Future<void> _pickModel() async {
    List<String> models = [];
    String? err;
    try {
      final r = await Api.instance.post('/api/models', {});
      models = (r['models'] as List? ?? [])
          .map((m) => (m is Map ? m['id'] : m).toString())
          .toList();
    } catch (e) {
      err = e.toString();
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.bgRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .62,
          minChildSize: .35,
          maxChildSize: .92,
          builder: (ctx, scroll) => Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38, height: 4,
                decoration: BoxDecoration(
                  color: Ag.lineHi, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                child: Row(
                  children: [
                    const Icon(Icons.memory_rounded, size: 16, color: Ag.cyan),
                    const SizedBox(width: 8),
                    const Text('Pilih model',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text('${models.length}',
                        style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                  ],
                ),
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text('Gagal ambil model: $err',
                      style: const TextStyle(color: Ag.danger, fontSize: 12)),
                ),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 20),
                  itemCount: models.length,
                  itemBuilder: (_, i) {
                    final id = models[i];
                    final active = id == Api.instance.model;
                    return ListTile(
                      dense: true,
                      onTap: () async {
                        await Api.instance.saveModel(id);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) setState(() {});
                      },
                      leading: Icon(
                        active ? Icons.radio_button_checked : Icons.radio_button_off,
                        size: 17,
                        color: active ? Ag.cyan : Ag.dimmer,
                      ),
                      title: Text(id,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontFamily: 'monospace',
                            color: active ? Ag.text : Ag.dim,
                          )),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _newSession() async {
    try {
      final r = await Api.instance.post('/api/sessions', {});
      final id = (r['id'] ?? '').toString();
      if (id.isEmpty) return;
      await Api.instance.saveConnection(sessionId: id);
      widget.chat.bubbles.clear();
      await widget.chat.connect();
      widget.onSessionChanged?.call();
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal sesi baru: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = Api.instance.model;
    final sid = Api.instance.cfg.sessionId;
    final pad = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 10 + pad * 0),
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(top: BorderSide(color: Ag.line)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _Chip(
                  icon: Icons.memory_rounded,
                  label: model.isEmpty ? 'pilih model' : model,
                  tone: model.isEmpty ? Ag.clay : Ag.cyan,
                  onTap: _pickModel,
                ),
                const SizedBox(width: 7),
                _Chip(
                  icon: Icons.add_comment_outlined,
                  label: sid.isEmpty ? 'default' : sid,
                  tone: Ag.dim,
                  onTap: _newSession,
                ),
                if (!widget.online) ...[
                  const SizedBox(width: 7),
                  const _Chip(
                    icon: Icons.wifi_off_rounded,
                    label: 'offline',
                    tone: Ag.danger,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 168),
                  decoration: BoxDecoration(
                    color: Ag.panel,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Ag.line),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: TextField(
                    controller: widget.controller,
                    minLines: 1,
                    maxLines: 7,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(fontSize: 14, height: 1.45),
                    decoration: const InputDecoration(
                      hintText: 'Tanya atau perintah…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (widget.busy)
                _RoundBtn(icon: Icons.stop_rounded, color: Ag.danger, onTap: widget.onStop)
              else
                _RoundBtn(
                  icon: Icons.arrow_upward_rounded,
                  gradient: _hasText,
                  onTap: _hasText ? widget.onSend : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label, required this.tone, this.onTap});
  final IconData icon;
  final String label;
  final Color tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: tone.withOpacity(.10),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: tone.withOpacity(.30)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: tone),
            const SizedBox(width: 5),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: tone,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({
    required this.icon,
    required this.onTap,
    this.gradient = false,
    this.color,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final bool gradient;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: enabled ? 1 : .38,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: gradient ? Ag.grad : null,
            color: gradient ? null : (color ?? Ag.panel),
            borderRadius: BorderRadius.circular(16),
            border: gradient ? null : Border.all(color: Ag.line),
            boxShadow: gradient ? Ag.glow(Ag.violet, blur: 18, y: 6) : null,
          ),
          child: Icon(icon, size: 21, color: Colors.white),
        ),
      ),
    );
  }
}
