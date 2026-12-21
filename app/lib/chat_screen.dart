import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'attachment_model.dart';
import 'attachment_view.dart';
import 'chat_controller.dart';
import 'chat_search_bar.dart';
import 'command_card.dart';
import 'command_palette.dart';
import 'composer_attachments.dart';
import 'control_island.dart';
import 'design_tokens.dart';
import 'display_prefs.dart';
import 'export_chat.dart';
import 'github_sheet.dart';
import 'model_picker.dart';
import 'prompt_library.dart';
import 'prompt_sheet.dart';
import 'markdown_view.dart';
import 'models.dart';
import 'myosa_android_bridge.dart';
import 'screen_capture.dart';
import 'theme.dart';
import 'tool_output_view.dart';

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
  final List<Attachment> _draft = [];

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
    if (t.trim().isEmpty && _draft.isEmpty) return;
    widget.controller.send(t, attachments: List.of(_draft));
    _input.clear();
    setState(() => _draft.clear());
    _autoScroll = true;
    _jumpToBottom(animate: true);
    if (_title == 'Percakapan baru' && t.trim().isNotEmpty) {
      setState(() => _title =
          t.trim().length > 60 ? '${t.trim().substring(0, 60)}…' : t.trim());
    }
  }

  /// Pilih lampiran dari galeri/kamera (dialog sistem, bukan akses diam-diam).
  Future<void> _attach() async {
    final picked = await AttachSheet.show(context, onScreenshot: _screenshot);
    if (picked == null || !mounted) return;
    _addDraft(picked);
  }

  void _addDraft(PickedAttachment picked) {
    if (_draft.length >= 6) {
      _snack('Maksimal 6 lampiran per pesan');
      return;
    }
    setState(() => _draft.add(picked.toAttachment()));
  }

  /// Screenshot: dialog persetujuan Android -> capture -> pratinjau -> aksi user.
  Future<void> _screenshot() async {
    final flow = ScreenCaptureFlow.instance;
    final ok = await flow.start(context);
    if (!mounted) return;
    if (!ok) {
      _snack(flow.error.isEmpty ? 'Screen capture tidak dimulai' : flow.error);
      return;
    }
    var shot = await flow.capture();
    while (shot != null) {
      if (!mounted) return;
      final img = shot;
      // ignore: use_build_context_synchronously - dijaga `mounted` tepat di atas.
      final choice = await ScreenshotPreviewDialog.show(context,
          image: img, onRetake: () async => null);
      if (!mounted) return;
      if (choice == 'retake') {
        final again = await flow.start(context);
        if (!again) {
          if (mounted) _snack(flow.error);
          return;
        }
        shot = await flow.capture();
        continue;
      }
      if (choice == 'send') {
        final text = _input.text;
        _input.clear();
        widget.controller.send(text, attachments: [shot.toAttachment()]);
        return;
      }
      if (choice == 'attach') {
        _addDraft(shot);
        return;
      }
      return;
    }
    if (mounted && shot == null) _snack(flow.error.isEmpty ? 'Screenshot gagal' : flow.error);
  }

  /// Bubble tool phone terakhir — sumber data Dynamic Island.
  Bubble? get _lastPhone {
    final list = widget.controller.bubbles;
    for (var i = list.length - 1; i >= 0; i--) {
      final b = list[i];
      if (b.kind == BubbleKind.tool && b.tool == 'phone') return b;
    }
    return null;
  }

  /// Riwayat aksi phone terakhir (terbaru dulu) untuk chip di island.
  List<String> get _phoneHistory {
    final out = <String>[];
    final list = widget.controller.bubbles;
    for (var i = list.length - 1; i >= 0 && out.length < 4; i--) {
      final b = list[i];
      if (b.kind != BubbleKind.tool || b.tool != 'phone') continue;
      final a = b.argsPreview;
      if (a.isEmpty) continue;
      if (out.contains(a)) continue;
      out.add(a.length > 28 ? '${a.substring(0, 28)}…' : a);
    }
    return out;
  }

  /// True selama Myosa masih mengendalikan HP.
  ///
  /// Bukan hanya saat bubble `phone` berstatus pending: agent bisa berpikir
  /// beberapa detik di antara aksi. Island bertahan sampai tidak ada aksi
  /// phone selama [_phoneIdle] (atau sampai giliran selesai).
  bool get _phoneActive {
    if (widget.controller.phoneControl) return true;
    final b = _lastPhone;
    if (b == null) return false;
    if (b.pending) return true;
    final ts = b.ts;
    if (ts == null) return false;
    final umur = DateTime.now().difference(ts).inSeconds;
    return umur <= _phoneIdle;
  }

  /// Aksi terakhir: dari perangkat (jika ada) lalu dari bubble tool.
  String get _phoneActionText {
    final act = widget.controller.phoneAction;
    if (act.isNotEmpty) return act;
    return _lastPhone?.argsPreview ?? '';
  }

  /// Riwayat aksi: gabungan dari perangkat dan bubble, maks 4.
  List<String> get _phoneHistoryAll {
    final out = <String>[];
    for (final h in widget.controller.phoneHistory) {
      if (h.isNotEmpty && !out.contains(h)) out.add(h);
    }
    for (final h in _phoneHistory) {
      if (h.isNotEmpty && !out.contains(h)) out.add(h);
    }
    return out.take(4).toList();
  }

  /// Lama island bertahan setelah aksi phone terakhir (detik).
  static const int _phoneIdle = 45;

  // ---------------------------------------------------------------- pencarian
  /// Pencarian di dalam percakapan: filter bubble + sorot kemunculan.
  bool _searchOn = false;
  final _searchCtl = TextEditingController();
  String _query = '';
  int _hitIndex = 0;

  List<Bubble> _filtered(List<Bubble> list) {
    final q = _query.trim().toLowerCase();
    if (!_searchOn || q.isEmpty) return list;
    return list.where((b) {
      if (b.text.toLowerCase().contains(q)) return true;
      if (b.tool.toLowerCase().contains(q)) return true;
      if (b.argsPreview.toLowerCase().contains(q)) return true;
      if (b.output.toLowerCase().contains(q)) return true;
      return false;
    }).toList();
  }

  void _openSearch() {
    setState(() {
      _searchOn = true;
      _hitIndex = 0;
    });
  }

  void _closeSearch() {
    setState(() {
      _searchOn = false;
      _query = '';
      _hitIndex = 0;
      _searchCtl.clear();
    });
  }

  Future<void> _exportChat() async {
    final md = ChatExporter.toMarkdown(
      widget.controller.bubbles,
      title: _title,
      model: Api.instance.model,
    );
    await Clipboard.setData(ClipboardData(text: md));
    _snack('Transkrip Markdown disalin (${md.length} karakter)');
  }

  Future<void> _pickModel() async {
    final m = await showModelPicker(context);
    if (!mounted || m == null) return;
    _snack('Model: $m');
  }

  Future<void> _openPrompts() async {
    await PromptLibrary.instance.load();
    if (!mounted) return;
    final pick = await showModalBottomSheet<PromptItem>(
      context: context,
      backgroundColor: Ag.bgRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => const PromptSheet(),
    );
    if (!mounted || pick == null) return;
    setState(() => _input.text = pick.body);
    _input.selection =
        TextSelection.collapsed(offset: _input.text.length);
  }

  /// Menu aksi cepat: cari, pustaka prompt, ekspor, model, ukuran teks.
  /// Pilih ukuran teks dari daftar.
  Future<void> _pickTextScale() async {
    final scope = TextScaleScope.of(context);
    if (scope == null) return;
    final picked = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: Ag.bgRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text('Ukuran teks',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Ag.text)),
            ),
            for (final s in DisplayPrefs.scales)
              Pressable(
                onTap: () => Navigator.pop(context, s),
                borderRadius: Ds.brSm,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  decoration: BoxDecoration(
                    color: (DisplayPrefs.instance.scale - s).abs() < 0.01
                        ? Ag.violet.withOpacity(.12)
                        : Colors.transparent,
                    borderRadius: Ds.brSm,
                  ),
                  child: Row(
                    children: [
                      Text('${(s * 100).round()}%',
                          style: const TextStyle(
                              fontFamily: Ag.mono,
                              fontSize: 11.5,
                              color: Ag.text)),
                      const SizedBox(width: 10),
                      Text('Aa',
                          style: TextStyle(
                              fontFamily: Ag.mono,
                              fontSize: 11 * s,
                              color: Ag.dim)),
                      const Spacer(),
                      if ((DisplayPrefs.instance.scale - s).abs() < 0.01)
                        const Icon(Icons.check_rounded,
                            size: 15, color: Ag.violet),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await scope.setScale(picked);
    if (!mounted) return;
    _snack('Ukuran teks: ${DisplayPrefs.instance.label}');
  }

  /// Lembar GitHub: info repo, PR terbuka, dan penjelajah berkas.
  Future<void> _openGithub() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.bgRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => const GithubSheet(),
    );
  }

  /// Palet perintah: satu pintu untuk semua aksi chat.
  Future<void> _openPalette() async {
    final picked = await showCommandPalette(context, const [
      PaletteAction(
          id: 'search',
          title: 'Cari di percakapan',
          icon: Icons.search_rounded,
          group: 'Chat'),
      PaletteAction(
          id: 'prompts',
          title: 'Pustaka prompt',
          icon: Icons.auto_awesome_outlined,
          group: 'Chat'),
      PaletteAction(
          id: 'export',
          title: 'Ekspor transkrip (Markdown)',
          icon: Icons.ios_share_rounded,
          group: 'Chat'),
      PaletteAction(
          id: 'model',
          title: 'Ganti model',
          icon: Icons.memory_outlined,
          group: 'Model'),
      PaletteAction(
          id: 'text',
          title: 'Ukuran teks',
          icon: Icons.format_size_rounded,
          group: 'Tampilan'),
      PaletteAction(
          id: 'github',
          title: 'GitHub: repo, PR, berkas',
          icon: Icons.hub_outlined,
          group: 'Integrasi'),
    ]);
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'search':
        _openSearch();
      case 'prompts':
        await _openPrompts();
      case 'export':
        await _exportChat();
      case 'model':
        await _pickModel();
      case 'text':
        await _pickTextScale();
      case 'github':
        await _openGithub();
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
            controlling: c.bubbles.any((b) =>
                b.kind == BubbleKind.tool && b.pending && b.tool == 'phone'),
            onMenu: widget.onOpenDrawer,
            onNew: () => widget.onSessionChanged?.call(),
            onMore: _openPalette,
          ),
          if (_searchOn)
            ChatSearchBar(
              controller: _searchCtl,
              hits: _filtered(bubbles).length,
              current: _filtered(bubbles).isEmpty
                  ? 0
                  : (_hitIndex % _filtered(bubbles).length) + 1,
              onChanged: (v) => setState(() {
                _query = v;
                _hitIndex = 0;
              }),
              onPrev: _query.trim().isEmpty
                  ? null
                  : () => setState(() => _hitIndex--),
              onNext: _query.trim().isEmpty
                  ? null
                  : () => setState(() => _hitIndex++),
              onClose: _closeSearch,
            ),
          ControlIsland(
            active: _phoneActive,
            busy: c.busy,
            action: _phoneActionText,
            startedAt: _phoneActive ? (_lastPhone?.ts ?? DateTime.now()) : null,
            history: _phoneHistoryAll,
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
                        itemCount: _filtered(bubbles).length,
                        itemBuilder: (_, i) => _MessageRow(
                          bubble: _filtered(bubbles)[i],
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
          AnimatedBuilder(
            animation: ScreenCaptureFlow.instance,
            builder: (_, __) {
              final flow = ScreenCaptureFlow.instance;
              if (!flow.active) return const SizedBox.shrink();
              return CaptureActiveBar(
                capturing: flow.capturing,
                onStop: flow.stop,
              );
            },
          ),
          _Composer(
            controller: _input,
            chat: c,
            busy: c.busy,
            online: c.state == ConnState.online,
            draft: _draft,
            onRemoveDraft: (a) => setState(() => _draft.remove(a)),
            onSend: _send,
            onStop: c.stop,
            onAttach: _attach,
            onCancelUpload: c.cancelUpload,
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
    this.onMore,
    this.controlling = false,
  });

  final String title;
  final bool online;
  final bool busy;
  final String status;
  final VoidCallback onMenu;
  final VoidCallback onNew;
  final VoidCallback? onMore;
  final bool controlling;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 4),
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
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            ),
          ),
          MyosaAvatar(size: 28, active: busy || controlling),
          const SizedBox(width: 10),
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
                      fontSize: 13, fontWeight: FontWeight.w600, color: Ag.text),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: StatusPill(
                        label: controlling
                            ? 'mengontrol layar HP'
                            : (busy ? 'berpikir…' : (online ? 'online' : status)),
                        color: controlling || busy
                            ? Ag.violet
                            : (online ? Ag.sage : Ag.danger),
                        compact: true,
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
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
          if (onMore != null)
            IconButton(
              onPressed: onMore,
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              color: Ag.dim,
              tooltip: 'Aksi lain',
              splashRadius: 18,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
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

  static const _saran = <({IconData icon, String title, String ask})>[
    (
      icon: Icons.folder_open_rounded,
      title: 'Ringkas folder /root',
      ask: 'Lihat isi folder /root lalu ringkas 5 file terbaru',
    ),
    (
      icon: Icons.monitor_heart_outlined,
      title: 'Cek kesehatan server',
      ask: 'Cek kesehatan server: disk, memori, layanan',
    ),
    (
      icon: Icons.search_rounded,
      title: 'Cari isi berkas',
      ask: 'Cari file yang mengandung kata "myosa" di /root',
    ),
    (
      icon: Icons.sticky_note_2_outlined,
      title: 'Rangkum catatan',
      ask: 'Baca catatan terakhir dan rangkum',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 34, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FadeSlideIn(
            child: Center(
              child: Column(
                children: [
                  MyosaAvatar(size: 74),
                  SizedBox(height: 16),
                  Text(
                    'Halo, saya Myosa',
                    style: TextStyle(
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        color: Ag.text,
                        letterSpacing: -.3),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Agen AI yang bekerja langsung di servermu.\nTanya apa saja, atau mulai dari saran di bawah.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5, color: Ag.dimmer, height: 1.55),
                  ),
                  SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StatusPill(label: 'server siap', color: Ag.sage, compact: true),
                      SizedBox(width: 6),
                      StatusPill(label: 'L1 normal', color: Ag.violet, compact: true),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 30),
          const SectionLabel('mulai cepat', icon: Icons.auto_awesome_outlined),
          ..._saran.asMap().entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FadeSlideIn(
                  delay: Duration(milliseconds: 40 * (e.key + 1)),
                  child: SuggestionCard(
                    icon: e.value.icon,
                    title: e.value.title,
                    subtitle: e.value.ask,
                    onTap: () => onPick(e.value.ask),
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
        final atts = bubble.attachments;
        final failed = atts.any((a) =>
            a.status == UploadStatus.failed || a.status == UploadStatus.cancelled);
        final uploadingNow = atts.any((a) => a.busy);
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                  decoration: const BoxDecoration(
                    color: Ag.bubbleUser,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(18),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (atts.isNotEmpty) AttachmentStrip(items: atts),
                      if (bubble.text.isNotEmpty)
                        Text(bubble.text,
                            style: const TextStyle(
                                fontSize: 14.5,
                                height: 1.5,
                                color: Ag.text,
                                letterSpacing: -0.1)),
                      if (uploadingNow)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.6,
                                  color: Ag.violet,
                                  value: atts.isEmpty
                                      ? null
                                      : atts
                                          .map((a) => a.progress)
                                          .reduce((x, y) => x < y ? x : y),
                                ),
                              ),
                              const SizedBox(width: 7),
                              const Text('Mengunggah…',
                                  style: TextStyle(fontSize: 10.5, color: Ag.dimmer)),
                              const Spacer(),
                              InkWell(
                                onTap: controller.cancelUpload,
                                child: const Text('Batal',
                                    style: TextStyle(fontSize: 10.5, color: Ag.danger)),
                              ),
                            ],
                          ),
                        ),
                      if (failed)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, size: 13, color: Ag.danger),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  atts.firstWhere((a) => a.error.isNotEmpty,
                                          orElse: () => atts.first)
                                      .error,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      const TextStyle(fontSize: 10.5, color: Ag.danger),
                                ),
                              ),
                              InkWell(
                                onTap: () => controller.retry(bubble),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 4),
                                  child: Text('Coba lagi',
                                      style:
                                          TextStyle(fontSize: 10.5, color: Ag.violet)),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

      case BubbleKind.agent:
        final empty = bubble.text.isEmpty && bubble.attachments.isEmpty;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 26,
                height: 26,
                margin: const EdgeInsets.only(top: 2, right: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Ag.panel,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Ag.line),
                ),
                child: Image.asset('assets/img/myosa_logo.png',
                    width: 16, filterQuality: FilterQuality.medium),
              ),
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 560),
                  padding: empty
                      ? const EdgeInsets.fromLTRB(12, 10, 12, 10)
                      : const EdgeInsets.fromLTRB(13, 10, 13, 8),
                  decoration: const BoxDecoration(
                    color: Ag.bubbleAgent,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(5),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                  ),
                  child: empty
                      ? const _ThinkingDots()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (bubble.attachments.isNotEmpty)
                              AttachmentStrip(items: bubble.attachments),
                            if (bubble.text.isNotEmpty) MarkdownView(bubble.text),
                            if (bubble.pending && bubble.text.isNotEmpty)
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: _BlinkingCursor(),
                              ),
                            if (!bubble.pending && bubble.text.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: _MsgActions(text: bubble.text),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: 26),
            ],
          ),
        );

      case BubbleKind.tool:
        return CommandCard(bubble: bubble);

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

  Color get _tone {
    final b = widget.bubble;
    if (b.pending) return Ag.clay;
    return b.ok ? Ag.sage : Ag.danger;
  }

  String get _stateLabel {
    final b = widget.bubble;
    if (b.pending) return 'menjalankan';
    return b.ok ? 'selesai' : 'gagal';
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bubble;
    final has = b.output.isNotEmpty;
    final tone = _tone;

    return Container(
      margin: const EdgeInsets.only(bottom: 10, left: 31),
      decoration: BoxDecoration(
        color: Ag.bgRaised,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: has ? () => setState(() => _open = !_open) : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: tone.withOpacity(.13),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: tone.withOpacity(.42)),
                    ),
                    child: Center(
                      child: b.pending
                          ? SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: tone),
                            )
                          : Icon(
                              b.ok ? Icons.check_rounded : Icons.priority_high_rounded,
                              size: 13,
                              color: tone,
                            ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                b.tool,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Ag.text),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: tone.withOpacity(.12),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                _stateLabel,
                                style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: .3,
                                    color: tone),
                              ),
                            ),
                          ],
                        ),
                        if (b.argsPreview.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              b.argsPreview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontFamily: Ag.mono,
                                  fontSize: 9.8,
                                  color: Ag.dimmer),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (has)
                    Icon(_open ? Icons.expand_less : Icons.expand_more,
                        size: 17, color: Ag.dimmer),
                ],
              ),
            ),
          ),
          if (_open && has)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: ToolOutputView(text: b.output, ok: b.ok),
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

/// Composer: multiline, tombol lampiran, pratinjau lampiran, kirim/stop.
class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.chat,
    required this.busy,
    required this.online,
    required this.onSend,
    required this.onStop,
    required this.onAttach,
    this.draft = const [],
    this.onRemoveDraft,
    this.onCancelUpload,
  });

  final TextEditingController controller;
  final ChatController chat;
  final bool busy;
  final bool online;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onAttach;
  final List<Attachment> draft;
  final void Function(Attachment)? onRemoveDraft;
  final VoidCallback? onCancelUpload;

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
    final has = widget.controller.text.trim().isNotEmpty ||
        widget.draft.isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  void didUpdateWidget(covariant _Composer old) {
    super.didUpdateWidget(old);
    _watch();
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.draft.isNotEmpty && widget.onRemoveDraft != null)
            AttachmentPreviewRow(
              items: widget.draft,
              onRemove: widget.onRemoveDraft!,
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                onPressed: widget.onAttach,
                icon: const Icon(Icons.add_circle_outline, size: 21),
                color: Ag.dimmer,
                tooltip: 'Lampiran (galeri, kamera, screenshot)',
                splashRadius: 18,
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              ),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 170),
                  decoration: BoxDecoration(
                    color: Ag.field,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Ag.line),
                  ),
                  child: TextField(
                    controller: widget.controller,
                    minLines: 1,
                    maxLines: 8,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.newline,
                    onChanged: (_) => _watch(),
                    style: const TextStyle(fontSize: 13.5, height: 1.45),
                    decoration: InputDecoration(
                      hintText: widget.draft.isEmpty
                          ? 'Tanya Myosa…'
                          : 'Tambah keterangan untuk lampiran…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      isDense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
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

/// Aksi di bawah jawaban agent: salin teks atau bagikan ke aplikasi lain.
class _MsgActions extends StatefulWidget {
  const _MsgActions({required this.text});
  final String text;

  @override
  State<_MsgActions> createState() => _MsgActionsState();
}

class _MsgActionsState extends State<_MsgActions> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Jawaban disalin'),
      duration: Duration(milliseconds: 1000),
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

  Widget _btn(IconData icon, String label, VoidCallback onTap, {Color? color}) {
    return InkWell(
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color ?? Ag.dimmer),
            const SizedBox(width: 5),
            Text(label,
                style: TextStyle(fontSize: 10.5, color: color ?? Ag.dimmer)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _btn(
          _copied ? Icons.check_rounded : Icons.copy_rounded,
          _copied ? 'Tersalin' : 'Salin',
          _copy,
          color: _copied ? Ag.sage : null,
        ),
        const SizedBox(width: 4),
        _btn(Icons.ios_share_rounded, 'Bagikan', _share),
      ],
    );
  }
}

/// Kursor kecil yang berkedip selama agent masih menulis jawaban.
class _BlinkingCursor extends StatefulWidget {
  const _BlinkingCursor();

  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 620))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _c,
      child: Container(
        width: 7,
        height: 15,
        decoration: BoxDecoration(
          color: Ag.violet,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
