import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'agent_models.dart';
import 'api.dart';
import 'attachment_model.dart';
import 'attachment_view.dart';
import 'artifacts_v400.dart';
import 'chat_controller.dart';
import 'chat_mode.dart';
import 'chat_native.dart';
import 'chat_rich.dart';
import 'projects_v400.dart';
import 'voice_v400.dart';
import 'slash_commands.dart';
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
  List<SlashCommand> _slashSaran = const [];

  void _onModeChanged() {
    if (mounted) setState(() {});
  }

  final _scroll = ScrollController();
  bool _autoScroll = true;
  bool _showJump = false;
  String _title = 'Percakapan baru';
  final List<Attachment> _draft = [];

  @override
  void initState() {
    super.initState();
    ChatModeStore.instance.addListener(_onModeChanged);
    widget.controller.addListener(_onState);
    _scroll.addListener(_onScroll);
    _loadTitle();
  }

  @override
  void dispose() {
    ChatModeStore.instance.removeListener(_onModeChanged);
    _islandTimer?.cancel();
    widget.controller.removeListener(_onState);
    _scroll.removeListener(_onScroll);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadTitle() async {
    try {
      final r = await Api.instance
          .get('/api/sessions/${Uri.encodeComponent(widget.activeSessionId)}');
      if (!mounted) return;
      setState(() => _title = (r['title'] ?? 'Percakapan baru').toString());
    } catch (_) {
      // sesi baru / belum tersimpan: biarkan judul bawaan
    }
  }

  void _onState() {
    if (!mounted) return;
    _scheduleIslandOff();
    setState(() {});
    if (_autoScroll) _jumpToBottom();
  }

  /// Ambang "di bawah": pakai batas 160px agar indikator panah muncul
  /// sebelum pesan terakhir benar-benar hilang (seperti ChatGPT).
  static const _bottomSlack = 160;

  bool get _nearBottom {
    if (!_scroll.hasClients) return true;
    final p = _scroll.position;
    return p.pixels >= p.maxScrollExtent - _bottomSlack;
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atBottom = _nearBottom;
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
            duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  Future<void> _send() async {
    final t = _input.text;
    if (t.trim().isEmpty && _draft.isEmpty) return;
    // Perintah garis miring (/help, /model, /mode, /mcp, ...) dijalankan lokal
    // tanpa dikirim ke model, mirip Claude Code / ChatGPT.
    if (t.trim().startsWith('/') && _draft.isEmpty) {
      _input.clear();
      setState(() => _slashSaran = const []);
      final r = await runSlashCommand(t);
      if (!mounted || r == null) return;
      if (r.body == '__SEND__') {
        widget.controller.send(t.trim());
        _jumpToBottom(animate: true);
        return;
      }
      if (r.body == '__MODEL_PICKER__') {
        await _pickModel();
        return;
      }
      if (r.body.startsWith('__UI:')) {
        final which = r.body.substring(5);
        switch (which) {
          case 'export':
            await _exportChat();
          case 'prompts':
            await _openPrompts();
          case 'clear':
            widget.controller.reset();
          case 'new':
            widget.controller.reset();
        }
        return;
      }
      widget.controller.addBubble(Bubble(
        kind: BubbleKind.tool,
        tool: r.title,
        output: r.body,
        ok: r.ok,
        ts: DateTime.now(),
      ));
      _jumpToBottom(animate: true);
      return;
    }
    widget.controller.send(t, attachments: List.of(_draft));
    _input.clear();
    setState(() {
      _draft.clear();
      _autoScroll = true;
      _showJump = false;
    });
    _jumpToBottom(animate: true);
    // beberapa frame setelahnya (tinggi list berubah) pastikan tetap di dasar
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _autoScroll) _jumpToBottom();
    });
    if (_title == 'Percakapan baru' && t.trim().isNotEmpty) {
      setState(() => _title =
          t.trim().length > 60 ? '${t.trim().substring(0, 60)}…' : t.trim());
    }
  }

  /// Regenerasi: kirim ulang pesan user terakhir (bubble jawaban lama dibiarkan
  /// sebagai riwayat, jawaban baru mengalir di bawahnya).
  void _regenerate() {
    final c = widget.controller;
    if (c.busy) return;
    for (final b in c.bubbles.reversed) {
      if (b.kind == BubbleKind.user && b.text.trim().isNotEmpty) {
        c.send(b.text.trim());
        _autoScroll = true;
        _jumpToBottom(animate: true);
        _snack('Meminta jawaban baru…');
        return;
      }
    }
  }

  /// Kirim ulang satu pesan user tertentu (aksi "Putar ulang" di balon user).
  void _retrySend(Bubble b) {
    if (widget.controller.busy || b.text.trim().isEmpty) return;
    widget.controller.send(b.text.trim());
    _autoScroll = true;
    _jumpToBottom(animate: true);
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
    if (mounted && shot == null) {
      _snack(flow.error.isEmpty ? 'Screenshot gagal' : flow.error);
    }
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
  /// v3.3.0: island TIDAK boleh menempel lama setelah kendali selesai.
  ///  * selama agent masih bekerja (`busy`): tampil bila ada aksi phone baru
  ///    atau perangkat melaporkan controlling;
  ///  * setelah giliran selesai: hanya masa tenggang singkat [_phoneIdle]
  ///    (5 dtk) lalu hilang.
  bool get _phoneActive {
    if (widget.controller.phoneControl) return true;
    if (widget.controller.phoneRecentlyControlled(
        const Duration(seconds: _phoneIdle))) {
      return true;
    }
    final b = _lastPhone;
    if (b == null) return false;
    if (b.pending) return true;
    // Setelah giliran selesai island langsung mati (bukan menunggu 45 dtk).
    if (!widget.controller.busy) return false;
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
  static const int _phoneIdle = 5;

  Timer? _islandTimer;

  /// Jadwalkan rebuild supaya island hilang sendiri saat masa tenggang habis.
  void _scheduleIslandOff() {
    _islandTimer?.cancel();
    if (!_phoneActive) return;
    _islandTimer = Timer(const Duration(seconds: _phoneIdle + 1), () {
      if (!mounted) return;
      if (widget.controller.phoneRecentlyControlled(
          const Duration(seconds: _phoneIdle))) {
        _scheduleIslandOff();
        return;
      }
      widget.controller.clearPhoneControl();
      setState(() {});
    });
  }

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

  /// Pilih mode tampilan percakapan (Native / Rich / Auto) — langsung berlaku
  /// untuk semua percakapan tanpa restart.
  Future<void> _pilihModeTampilan() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.bgRaised,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (sheetCtx) => SafeArea(
        child: AnimatedBuilder(
          animation: ChatModeStore.instance,
          builder: (_, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Row(children: [
                  Icon(Icons.chat_bubble_outline, size: 18, color: Ag.violet),
                  SizedBox(width: 8),
                  Text('Mode tampilan percakapan',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ]),
              ),
              for (final m in ChatMode.values)
                ListTile(
                  key: ValueKey('mode-${m.key}'),
                  leading: Icon(
                      ChatModeStore.instance.mode == m
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: ChatModeStore.instance.mode == m ? Ag.violet : Ag.dimmer),
                  title: Text(m.label, style: const TextStyle(fontSize: 13)),
                  subtitle: Text(m.desc,
                      style: const TextStyle(fontSize: 11, color: Ag.dimmer)),
                  onTap: () async {
                    await ChatModeStore.instance.set(m);
                    if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _bukaCanvas() async {
    final arts = <Artifact>[];
    for (final b in widget.controller.bubbles) {
      if (b.kind == BubbleKind.agent && b.text.isNotEmpty) {
        arts.addAll(extractArtifactsLocal(b.text));
      }
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.bgRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => ArtifactSheet(artifacts: arts),
    );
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
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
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
                  margin:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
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
      PaletteAction(
          id: 'chatmode',
          title: 'Mode tampilan (Native / Rich / Auto)',
          icon: Icons.chat_bubble_outline,
          group: 'Tampilan'),
      PaletteAction(
          id: 'project',
          title: 'Masukkan percakapan ke Project',
          icon: Icons.folder_outlined,
          group: 'Chat'),
      PaletteAction(
          id: 'canvas',
          title: 'Canvas / Artifacts',
          icon: Icons.auto_awesome_mosaic_rounded,
          group: 'Chat'),
    ]);
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'search':
        _openSearch();
      case 'prompts':
        await _openPrompts();
      case 'export':
        await _exportChat();
      case 'chatmode':
        await _pilihModeTampilan();
      case 'project':
        await showAssignProjectSheet(context, Api.instance.cfg.sessionId, () {
          _snack('Project diperbarui');
        });
      case 'canvas':
        await _bukaCanvas();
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
    if (_phoneActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleIslandOff();
      });
    }
    final bubbles = c.bubbles;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          _Header(
            online: c.state == ConnState.online,
            busy: c.busy,
            status: c.statusText,
            controlling: c.bubbles.any((b) =>
                b.kind == BubbleKind.tool && b.pending && b.tool == 'phone'),
            onMenu: widget.onOpenDrawer,
            onNew: () => widget.onSessionChanged?.call(),
            onMore: _openPalette,
            onStatusTap: _showStatus,
            model: Api.instance.model,
            onModelTap: _pickModel,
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
                bubbles.isEmpty ? const _EmptyChat() : _buildList(bubbles),
                if (_showJump)
                  Positioned(
                    right: 14,
                    bottom: 12,
                    child: Semantics(
                      button: true,
                      label: 'Gulir ke bawah',
                      child: Material(
                        color: Ag.panelHi,
                        shape: const CircleBorder(
                          side: BorderSide(color: Ag.lineHi),
                        ),
                        elevation: 2,
                        shadowColor: Colors.black54,
                        child: InkWell(
                          key: const ValueKey('jump-bottom'),
                          customBorder: const CircleBorder(),
                          onTap: () {
                            setState(() => _autoScroll = true);
                            _jumpToBottom(animate: true);
                          },
                          child: const SizedBox(
                            width: 38,
                            height: 38,
                            child: Icon(Icons.arrow_downward_rounded,
                                size: 18, color: Ag.text),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (c.busy && bubbles.isNotEmpty)
            _WorkingBar(startedAt: c.turnStartedAt, steps: c.steps),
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
          // area bawah: fade halus + saran (saat kosong) + composer kapsul
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Ag.bg.withOpacity(0), Ag.bg],
                stops: const [0, .35],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (bubbles.isEmpty)
                  _SuggestionStrip(onPick: (t) {
                    _input.text = t;
                    _send();
                  }),
                _Composer(
                  controller: _input,
                  saran: _slashSaran,
                  onChanged: () {
                    final s = matchSlashCommands(_input.text);
                    if (s.length != _slashSaran.length ||
                        (s.isNotEmpty && s.first.name != _slashSaran.first.name)) {
                      setState(() => _slashSaran = s);
                    }
                  },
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
          ),
        ],
      ),
    );
  }

  /// Daftar pesan dengan pemisah tanggal (Hari ini / Kemarin / tanggal)
  /// dan jarak antar-pesan yang lega ala ChatGPT.
  Widget _buildList(List<Bubble> bubbles) {
    final shown = _filtered(bubbles);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rows = <Widget>[];
    DateTime? lastDay;
    int lastAgentIdx = -1;
    for (var i = shown.length - 1; i >= 0; i--) {
      if (shown[i].kind == BubbleKind.agent &&
          shown[i].text.isNotEmpty &&
          !shown[i].pending) {
        lastAgentIdx = i;
        break;
      }
    }
    for (var i = 0; i < shown.length; i++) {
      final b = shown[i];
      final ts = b.ts;
      if (ts != null) {
        final day = DateTime(ts.year, ts.month, ts.day);
        if (lastDay == null || day != lastDay) {
          rows.add(_DateDivider(date: day, today: today));
          lastDay = day;
        }
      }
      rows.add(_MessageRow(
        key: ValueKey('msg-$i-${b.kind.name}'),
        bubble: b,
        controller: widget.controller,
        mode: ChatModeStore.instance.mode,
        isLastAgent: i == lastAgentIdx,
        onRegenerate: i == lastAgentIdx ? _regenerate : null,
        onRetrySend: b.kind == BubbleKind.user ? () => _retrySend(b) : null,
      ));
    }
    return ListView.builder(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
      itemCount: rows.length,
      itemBuilder: (_, i) => rows[i],
    );
  }

  /// Lembar rincian status server saat pil "Myosa AI" diketuk.
  void _showStatus() {
    final c = widget.controller;
    final online = c.state == ConnState.online;
    final perm = AgentSettings.instance.perm;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: online ? Ag.sage : Ag.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('Status server',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Ag.text)),
                ],
              ),
              const SizedBox(height: 12),
              StatRow('koneksi', online ? 'online' : c.statusText,
                  valueColor: online ? Ag.sage : Ag.danger),
              StatRow('izin', 'L$perm ${perm == 1 ? 'normal' : ''}'.trim()),
              StatRow('model', Api.instance.model),
              StatRow('server',
                  Uri.tryParse(Api.instance.cfg.httpBase)?.host ?? '-'),
              StatRow('judul', _title),
            ],
          ),
        ),
      ),
    );
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }
}

/// Header ramping ala aplikasi AI modern:
///  * kiri  : SATU tombol menu (membuka drawer) + logo kecil
///  * tengah: pil status "Myosa AI" (titik hijau = server siap) + "L1 normal",
///            bisa diketuk untuk membuka rincian status server
///  * kanan : satu tombol utama "Obrolan baru"
class _Header extends StatelessWidget {
  const _Header({
    required this.online,
    required this.busy,
    required this.status,
    required this.onMenu,
    required this.onNew,
    this.onMore,
    this.onStatusTap,
    this.controlling = false,
    this.model = '',
    this.onModelTap,
  });

  final bool online;
  final bool busy;
  final String status;
  final VoidCallback onMenu;
  final VoidCallback onNew;
  final VoidCallback? onMore;
  final VoidCallback? onStatusTap;
  final bool controlling;
  final String model;
  final VoidCallback? onModelTap;

  @override
  Widget build(BuildContext context) {
    final ready = online && !busy && !controlling;
    final dotColor =
        controlling || busy ? Ag.violet : (online ? Ag.sage : Ag.danger);
    final sub = controlling
        ? 'mengontrol layar HP'
        : (busy
            ? 'berpikir…'
            : (online ? 'server siap' : (status.isEmpty ? 'offline' : status)));

    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            // ---- kiri: satu-satunya tombol menu (buka drawer)
            Semantics(
              button: true,
              label: 'Menu',
              child: IconButton(
                key: const ValueKey('btn-menu'),
                onPressed: onMenu,
                icon: const Icon(Icons.menu_rounded, size: 22),
                color: Ag.dim,
                tooltip: 'Menu',
                splashRadius: 20,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
              ),
            ),
            // ---- tengah: pil status yang bisa diketuk
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      button: true,
                      label: 'Status server: $sub',
                      child: Pressable(
                        onTap: onStatusTap,
                        borderRadius: Ds.brPill,
                        child: Container(
                          key: const ValueKey('status-pill'),
                          constraints: const BoxConstraints(maxWidth: 230),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Ag.panel,
                            borderRadius: Ds.brPill,
                            border: Border.all(color: Ag.line, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MyosaAvatar(
                                  size: 20, active: busy || controlling),
                              const SizedBox(width: 7),
                              const Flexible(
                                child: Text(
                                  'Myosa AI',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Ag.text,
                                    letterSpacing: -.1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Container(
                                key: const ValueKey('status-dot'),
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: dotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(width: 1, height: 11, color: Ag.lineHi),
                              const SizedBox(width: 6),
                              Text(
                                'L1 normal',
                                maxLines: 1,
                                style: TextStyle(
                                  fontFamily: Ag.mono,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: ready ? Ag.violet : Ag.dim,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (model.isNotEmpty && onModelTap != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: InkWell(
                          key: const ValueKey('model-chip'),
                          onTap: onModelTap,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.auto_awesome,
                                    size: 9, color: Ag.dimmer),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    model,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 9.5,
                                        color: Ag.dimmer,
                                        letterSpacing: .1),
                                  ),
                                ),
                                const Icon(Icons.expand_more_rounded,
                                    size: 11, color: Ag.dimmer),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // ---- kanan: satu tombol utama "Obrolan baru"
            Semantics(
              button: true,
              label: 'Obrolan baru',
              child: IconButton(
                key: const ValueKey('btn-new-chat'),
                onPressed: onNew,
                icon: const Icon(Icons.edit_square, size: 20),
                color: Ag.text,
                tooltip: 'Obrolan baru',
                splashRadius: 20,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
              ),
            ),
            if (onMore != null)
              Semantics(
                button: true,
                label: 'Aksi lain',
                child: IconButton(
                  key: const ValueKey('btn-more'),
                  onPressed: onMore,
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                  color: Ag.dimmer,
                  tooltip: 'Aksi lain',
                  splashRadius: 20,
                  constraints:
                      const BoxConstraints(minWidth: 34, minHeight: 44),
                  padding: EdgeInsets.zero,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Layar kosong (welcome state): logo di tengah, sapaan singkat.
/// Kartu saran ada di [_SuggestionStrip] tepat di atas kolom input.
class _EmptyChat extends StatelessWidget {
  const _EmptyChat();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              minHeight: (c.maxHeight - 24).clamp(0, double.infinity)),
          child: const Center(
            child: FadeSlideIn(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MyosaAvatar(size: 76),
                  SizedBox(height: 18),
                  Text(
                    'Halo, ada yang bisa dibantu di server?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: Ag.text,
                      letterSpacing: -.3,
                      height: 1.3,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Myosa AI bekerja langsung di servermu.\nTanya apa saja, atau pilih saran di bawah.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5, color: Ag.dimmer, height: 1.55),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Deretan kartu saran yang dapat digeser horizontal (carousel), diletakkan
/// tepat di atas kolom input agar layar utama tidak penuh sesak.
class _SuggestionStrip extends StatelessWidget {
  const _SuggestionStrip({required this.onPick});
  final void Function(String) onPick;

  static const _saranPrompt = <({IconData icon, String title, String ask})>[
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
    return SizedBox(
      height: 52,
      child: ListView.separated(
        key: const ValueKey('saran-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        physics: const BouncingScrollPhysics(),
        itemCount: _saranPrompt.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final s = _saranPrompt[i];
          return Pressable(
            onTap: () => onPick(s.ask),
            borderRadius: Ds.brPill,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 210),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Ag.panel,
                borderRadius: Ds.brPill,
                border: Border.all(color: Ag.line, width: 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(s.icon, size: 15, color: Ag.violet),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Ag.text),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Satu baris pesan ala ChatGPT:
///  * user : balon lembut rata kanan (warna #2B2B33), maks 80% lebar
///  * agent: teks mengalir rata kiri TANPA balon + avatar logo kecil,
///           lalu baris aksi (Salin · Bagikan · Putar ulang · Umpan balik)
///  * tool / approval / error / notice tetap memakai kartu masing-masing.
class _MessageRow extends StatelessWidget {
  const _MessageRow({
    super.key,
    required this.bubble,
    required this.controller,
    this.mode = ChatMode.auto,
    this.isLastAgent = false,
    this.onRegenerate,
    this.onRetrySend,
  });

  final Bubble bubble;
  final ChatController controller;
  final ChatMode mode;

  /// Jawaban agent terakhir (boleh diregenerasi).
  final bool isLastAgent;
  final VoidCallback? onRegenerate;

  /// Kirim ulang pesan user (dipakai aksi "Putar ulang").
  final VoidCallback? onRetrySend;

  /// Ringkasan pemakaian giliran terakhir: "3 langkah · 4,2 dtk · 1,2k token".
  String get _summary {
    final st = controller.steps;
    final el = controller.elapsed;
    final tk = controller.tokensTotal;
    if (st <= 0 && el <= 0 && tk <= 0) return '';
    final parts = <String>[];
    if (st > 0) parts.add('$st langkah');
    if (el > 0) parts.add('${el.toStringAsFixed(1).replaceAll('.', ',')} dtk');
    if (tk > 0) {
      parts.add(tk >= 1000
          ? '${(tk / 1000).toStringAsFixed(1).replaceAll('.', ',')}k token'
          : '$tk token');
    }
    return parts.join(' · ');
  }

  /// Mode efektif untuk pesan ini (Auto Mode memilih per pesan).
  ChatMode get _effectiveMode {
    if (mode != ChatMode.auto) return mode;
    final rich = autoWantsRich(
      kind: bubble.kind.name,
      text: bubble.kind == BubbleKind.tool ? bubble.output : bubble.text,
      hasAttachments: bubble.attachments.isNotEmpty,
      hasApproval: bubble.kind == BubbleKind.approval,
      hasDiff: bubble.diffPreview.isNotEmpty,
      isError: bubble.kind == BubbleKind.error,
    );
    return rich ? ChatMode.rich : ChatMode.native;
  }

  /// Renderer netral: Native Chat, Rich Chat, atau Auto (resolver).
  /// Data bubble tidak berubah — hanya presentasinya yang berbeda.
  Widget _renderByMode(BuildContext context) {
    final eff = _effectiveMode;
    final nav = Navigator.of(context);
    final thinking = bubble.thinking.trim().isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(bottom: bubble.text.isEmpty ? 0 : 8),
            child: _ThinkingPanel(
              text: bubble.thinking,
              active: bubble.text.isEmpty && bubble.pending,
              seconds: bubble.thinkingSeconds,
            ),
          );
    final actions = bubble.kind == BubbleKind.agent &&
            !bubble.pending &&
            bubble.text.isNotEmpty
        ? _MsgActions(
            text: bubble.text,
            showRegenerate: isLastAgent && onRegenerate != null,
            onRegenerate: onRegenerate,
          )
        : null;
    if (eff == ChatMode.native) {
      return NativeChatRenderer(
        bubble: bubble,
        isLastAgent: isLastAgent,
        onRegenerate: onRegenerate,
        summary: isLastAgent ? _summary : '',
        thinkingWidget: thinking,
        actions: actions,
        onOpenArtifact: (a) => nav.push(
            MaterialPageRoute(builder: (_) => CanvasScreen(artifact: a))),
      );
    }
    return RichChatRenderer(
      bubble: bubble,
      thinkingWidget: thinking,
      actions: actions,
      summary: isLastAgent ? _summary : '',
      onApproval: (id, allow, {bool always = false}) =>
          controller.approve(id, allow, always: always),
      onOpenArtifact: (a) => nav.push(
          MaterialPageRoute(builder: (_) => CanvasScreen(artifact: a))),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Mode Native/Rich: pesan agent & tool dirender oleh renderer mode.
    // (Balon user tetap sama di semua mode.)
    if (bubble.kind != BubbleKind.user) {
      if (bubble.kind == BubbleKind.agent) return _agentBlockByMode(context);
      if (bubble.kind == BubbleKind.tool) return _renderByMode(context);
    }
    switch (bubble.kind) {
      case BubbleKind.user:
        return _userBubble();
      case BubbleKind.agent:
        return _agentBlock(context);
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
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Ag.danger.withOpacity(.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline, size: 16, color: Ag.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(bubble.text,
                    style: const TextStyle(
                        fontSize: 12.5, color: Ag.danger, height: 1.4)),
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

  // ------------------------------------------------------------------ user
  Widget _userBubble() {
    final atts = bubble.attachments;
    final failed = atts.any((a) =>
        a.status == UploadStatus.failed || a.status == UploadStatus.cancelled);
    final uploadingNow = atts.any((a) => a.busy);

    return Padding(
      padding: const EdgeInsets.only(bottom: 18, top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: LayoutBuilder(
              builder: (context, c) {
                final maxW = MediaQuery.of(context).size.width * .80;
                return GestureDetector(
                  onLongPress: bubble.text.isEmpty
                      ? null
                      : () async {
                          await Clipboard.setData(
                              ClipboardData(text: bubble.text));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Pesan disalin'),
                                duration: Duration(milliseconds: 900),
                              ),
                            );
                          }
                        },
                  child: Container(
                    constraints: BoxConstraints(maxWidth: maxW),
                    padding: const EdgeInsets.fromLTRB(15, 10, 15, 11),
                    decoration: const BoxDecoration(
                      color: Ag.bubbleUser,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(20),
                        topRight: Radius.circular(20),
                        bottomLeft: Radius.circular(20),
                        bottomRight: Radius.circular(6),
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
                                    style: TextStyle(
                                        fontSize: 10.5, color: Ag.dimmer)),
                                const Spacer(),
                                InkWell(
                                  onTap: controller.cancelUpload,
                                  child: const Text('Batal',
                                      style: TextStyle(
                                          fontSize: 10.5, color: Ag.danger)),
                                ),
                              ],
                            ),
                          ),
                        if (failed)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline,
                                    size: 13, color: Ag.danger),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    atts
                                        .firstWhere((a) => a.error.isNotEmpty,
                                            orElse: () => atts.first)
                                        .error,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 10.5, color: Ag.danger),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => controller.retry(bubble),
                                  child: const Padding(
                                    padding:
                                        EdgeInsets.symmetric(horizontal: 4),
                                    child: Text('Coba lagi',
                                        style: TextStyle(
                                            fontSize: 10.5, color: Ag.violet)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (onRetrySend != null && !bubble.pending)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 2),
              child: InkWell(
                onTap: onRetrySend,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh_rounded, size: 13, color: Ag.dimmer),
                      SizedBox(width: 4),
                      Text('Putar ulang',
                          style: TextStyle(fontSize: 10.5, color: Ag.dimmer)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- agent
  /// Agent block yang mengikuti mode tampilan aktif (Native/Rich/Auto).
  Widget _agentBlockByMode(BuildContext context) {
    final hasThinking = bubble.thinking.trim().isNotEmpty;
    final empty =
        bubble.text.isEmpty && bubble.attachments.isEmpty && !hasThinking;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            margin: const EdgeInsets.only(top: 1, right: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Ag.panel,
              shape: BoxShape.circle,
              border: Border.all(color: Ag.line),
            ),
            child: Image.asset('assets/img/myosa_logo.png',
                width: 15, filterQuality: FilterQuality.medium),
          ),
          Expanded(
            child: empty
                ? const Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: _ThinkingDots(),
                  )
                : _renderByMode(context),
          ),
        ],
      ),
    );
  }

  Widget _agentBlock(BuildContext context) {
    final nav = Navigator.of(context);
    final hasThinking = bubble.thinking.trim().isNotEmpty;
    final empty =
        bubble.text.isEmpty && bubble.attachments.isEmpty && !hasThinking;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // avatar kecil di kiri (seperti ikon ChatGPT/Gemini)
          Container(
            width: 26,
            height: 26,
            margin: const EdgeInsets.only(top: 1, right: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Ag.panel,
              shape: BoxShape.circle,
              border: Border.all(color: Ag.line),
            ),
            child: Image.asset('assets/img/myosa_logo.png',
                width: 15, filterQuality: FilterQuality.medium),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (empty)
                  const Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: _ThinkingDots(),
                  )
                else ...[
                  if (hasThinking)
                    Padding(
                      padding: EdgeInsets.only(bottom: bubble.text.isEmpty ? 0 : 8),
                      child: _ThinkingPanel(
                        text: bubble.thinking,
                        active: bubble.text.isEmpty && bubble.pending,
                        seconds: bubble.thinkingSeconds,
                      ),
                    ),
                  if (bubble.attachments.isNotEmpty)
                    AttachmentStrip(items: bubble.attachments),
                  if (bubble.text.isNotEmpty) MarkdownView(bubble.text),
                  if (!bubble.pending && bubble.text.isNotEmpty)
                    ...extractArtifactsLocal(bubble.text).map((a) => ArtifactCard(
                          artifact: a,
                          onOpen: () => nav.push(MaterialPageRoute(
                              builder: (_) => CanvasScreen(artifact: a))),
                        )),
                  if (bubble.pending && bubble.text.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: _BlinkingCursor(),
                    ),
                  if (!bubble.pending && bubble.text.isNotEmpty) ...[
                    if (isLastAgent && _summary.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(_summary,
                            style: const TextStyle(
                                fontFamily: Ag.mono,
                                fontSize: 9.5,
                                color: Ag.dimmer)),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _MsgActions(
                        text: bubble.text,
                        showRegenerate: isLastAgent && onRegenerate != null,
                        onRegenerate: onRegenerate,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Panel "berpikir" ala Claude / DeepSeek: header bisa dibuka-tutup,
/// menampilkan teks reasoning yang mengalir + lama berpikir saat selesai.
class _ThinkingPanel extends StatefulWidget {
  const _ThinkingPanel({
    required this.text,
    required this.active,
    this.seconds = 0,
  });

  final String text;

  /// True selama model masih mengalirkan teks berpikir.
  final bool active;
  final int seconds;

  @override
  State<_ThinkingPanel> createState() => _ThinkingPanelState();
}

class _ThinkingPanelState extends State<_ThinkingPanel>
    with SingleTickerProviderStateMixin {
  bool _open = true;
  bool _touched = false;
  final _scroll = ScrollController();
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _ThinkingPanel old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
    if (!_touched && old.active && !widget.active) {
      // selesai berpikir: otomatis menutup agar jawaban jadi fokus
      _open = false;
    }
    if (widget.active) _autoScroll();
  }

  void _autoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _label {
    if (widget.active) return 'Sedang berpikir…';
    final s = widget.seconds;
    if (s > 0) {
      return s < 60 ? 'Berpikir selama $s dtk' : 'Berpikir selama ${(s / 60).floor()} mnt';
    }
    return 'Pikiran';
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return Container(
      key: const ValueKey('thinking-panel'),
      decoration: BoxDecoration(
        color: Ag.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: active ? Ag.violet.withOpacity(.35) : Ag.line, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const ValueKey('thinking-header'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              setState(() {
                _touched = true;
                _open = !_open;
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 9, 9),
              child: Row(
                children: [
                  AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) => Icon(
                      active ? Icons.psychology_outlined : Icons.psychology,
                      size: 16,
                      color: active
                          ? Ag.violet.withOpacity(.55 + .45 * _c.value)
                          : Ag.dimmer,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? Ag.violet : Ag.dim,
                      ),
                    ),
                  ),
                  if (active)
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 1.6, color: Ag.violet),
                    ),
                  const SizedBox(width: 6),
                  Icon(_open ? Icons.expand_less : Icons.expand_more,
                      size: 17, color: Ag.dimmer),
                ],
              ),
            ),
          ),
          if (_open)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 11),
                child: Text(
                  widget.text.trim(),
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.55,
                    color: Ag.dim,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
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
            Text('.' * n,
                style: const TextStyle(fontSize: 12, color: Ag.violet)),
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
                              b.ok
                                  ? Icons.check_rounded
                                  : Icons.priority_high_rounded,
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
              child: ToolOutputView(
                text: b.output,
                ok: b.ok,
                tokensIn: b.tokensIn,
                tokensOut: b.tokensOut,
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
              Icon(
                  b.pending
                      ? Icons.shield_outlined
                      : Icons.check_circle_outline,
                  size: 15,
                  color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  b.pending ? 'Butuh izin: ${b.tool}' : b.text,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: color),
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
                      fontFamily: Ag.mono,
                      fontSize: 11,
                      color: Ag.text,
                      height: 1.45)),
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
              onTap: () =>
                  widget.controller.approve(b.approvalId, true, always: true),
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

/// Composer kapsul melayang (floating pill):
///  * "+" di kiri dalam kapsul (lampiran / alat cepat)
///  * teks "Tanya Myosa…" yang melebar otomatis maksimal 4 baris
///  * tombol kirim (panah atas) di kanan dalam kapsul
/// Dilengkapi jarak aman SafeArea + IME keyboard.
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
    this.onChanged,
    this.saran,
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
  final VoidCallback? onChanged;
  final List<SlashCommand>? saran;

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
    final has =
        widget.controller.text.trim().isNotEmpty || widget.draft.isNotEmpty;
    if (has != _hasText) setState(() => _hasText = has);
  }

  @override
  void didUpdateWidget(covariant _Composer old) {
    super.didUpdateWidget(old);
    _watch();
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      // jarak aman: keyboard (IME) + system navigation bar (SafeArea).
      // Saat keyboard naik, SafeArea bawah sudah ditangani sistem.
      padding: EdgeInsets.only(bottom: insets),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.saran != null && widget.saran!.isNotEmpty)
                SlashCommandMenu(
                  items: widget.saran!,
                  onPick: (c) {
                    widget.controller.text = '/${c.name} ';
                    widget.controller.selection = TextSelection.collapsed(
                        offset: widget.controller.text.length);
                    widget.onChanged?.call();
                  },
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6, left: 2, right: 2),
                child: Row(children: [
                  _WebSearchChip(onPick: (t) {
                    widget.controller.text = t;
                    widget.controller.selection = TextSelection.collapsed(
                        offset: widget.controller.text.length);
                    widget.onChanged?.call();
                  }),
                  const SizedBox(width: 6),
                  _LinkChip(onPick: (t) {
                    widget.controller.text = t;
                    widget.controller.selection = TextSelection.collapsed(
                        offset: widget.controller.text.length);
                    widget.onChanged?.call();
                  }),
                ]),
              ),
              if (widget.draft.isNotEmpty && widget.onRemoveDraft != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: AttachmentPreviewRow(
                    items: widget.draft,
                    onRemove: widget.onRemoveDraft!,
                  ),
                ),
              Container(
                key: const ValueKey('composer-pill'),
                decoration: BoxDecoration(
                  color: Ag.panel,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: Ag.line, width: 1),
                  boxShadow: Ds.softShadow(y: 4, blur: 16),
                ),
                padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // "+" lampiran / alat cepat
                    if (!widget.busy)
                      MicButton(onText: (t) {
                        widget.controller.text = t;
                        widget.controller.selection = TextSelection.collapsed(
                            offset: widget.controller.text.length);
                        widget.onChanged?.call();
                      }),
                    Semantics(
                      button: true,
                      label: 'Lampiran',
                      child: IconButton(
                        key: const ValueKey('composer-plus'),
                        onPressed: widget.onAttach,
                        icon: const Icon(Icons.add_rounded, size: 22),
                        color: Ag.dim,
                        tooltip: 'Lampiran (galeri, kamera, screenshot)',
                        splashRadius: 18,
                        constraints:
                            const BoxConstraints(minWidth: 38, minHeight: 38),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: TextField(
                          key: const ValueKey('composer-field'),
                          controller: widget.controller,
                          readOnly: widget.busy,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.newline,
                          onChanged: (_) {
                            _watch();
                            widget.onChanged?.call();
                          },
                          style: const TextStyle(
                              fontSize: 14, height: 1.4, color: Ag.text),
                          decoration: InputDecoration(
                            hintText: widget.busy
                                ? 'Tunggu sebentar…'
                                : (widget.draft.isEmpty
                                    ? 'Tanya Myosa…'
                                    : 'Tambah keterangan untuk lampiran…'),
                            hintStyle:
                                const TextStyle(color: Ag.dimmer, fontSize: 14),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 6),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: widget.busy
                          ? _SendBtn(
                              icon: Icons.stop_rounded,
                              danger: true,
                              onTap: widget.onStop)
                          : _SendBtn(
                              icon: Icons.arrow_upward_rounded,
                              enabled: _hasText && widget.online,
                              onTap: _hasText && widget.online
                                  ? widget.onSend
                                  : null,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
    return Semantics(
      button: true,
      label: danger ? 'Hentikan' : 'Kirim',
      child: InkWell(
        borderRadius: BorderRadius.circular(Ds.rPill),
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 140),
          opacity: on ? 1 : .35,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: danger ? Ag.danger : (on ? Ag.violet : Ag.panelHi),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: on ? Colors.white : Ag.dim),
          ),
        ),
      ),
    );
  }
}

/// Baris aksi di bawah jawaban agent (ala ChatGPT/Gemini):
/// Salin · Bagikan · Putar ulang (jawaban terakhir) · Umpan balik 👍/👎.
class _MsgActions extends StatefulWidget {
  const _MsgActions({
    required this.text,
    this.showRegenerate = false,
    this.onRegenerate,
  });
  final String text;
  final bool showRegenerate;
  final VoidCallback? onRegenerate;

  @override
  State<_MsgActions> createState() => _MsgActionsState();
}

class _MsgActionsState extends State<_MsgActions> {
  bool _copied = false;
  int _feedback = 0; // 0 belum, 1 suka, -1 tidak suka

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

  void _vote(int v) {
    setState(() => _feedback = _feedback == v ? 0 : v);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(_feedback == 1
          ? 'Terima kasih, umpan balik positif dicatat'
          : _feedback == -1
              ? 'Terima kasih, umpan balik dicatat'
              : 'Umpan balik dibatalkan'),
      duration: const Duration(milliseconds: 1100),
    ));
  }

  Widget _iconBtn(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    Color? color,
    bool active = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon,
              size: 16, color: active ? Ag.violet : (color ?? Ag.dimmer)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _iconBtn(
          _copied ? Icons.check_rounded : Icons.copy_rounded,
          _copied ? 'Tersalin' : 'Salin',
          _copy,
          color: _copied ? Ag.sage : null,
        ),
        _iconBtn(Icons.ios_share_rounded, 'Bagikan', _share),
        ReadAloudButton(text: widget.text),
        if (widget.showRegenerate && widget.onRegenerate != null)
          _iconBtn(Icons.refresh_rounded, 'Putar ulang jawaban',
              widget.onRegenerate!),
        _iconBtn(
            Icons.thumb_up_alt_outlined, 'Jawaban membantu', () => _vote(1),
            active: _feedback == 1),
        _iconBtn(Icons.thumb_down_alt_outlined, 'Jawaban kurang tepat',
            () => _vote(-1),
            active: _feedback == -1),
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

/// Indikator kerja di atas composer ala ChatGPT/Gemini:
/// spinner halus + "Myosa sedang berpikir… 3 dtk" selama agent bekerja.
class _WorkingBar extends StatefulWidget {
  const _WorkingBar({this.startedAt, this.steps = 0});
  final DateTime? startedAt;
  final int steps;

  @override
  State<_WorkingBar> createState() => _WorkingBarState();
}

class _WorkingBarState extends State<_WorkingBar> {
  Timer? _t;
  int _secs = 0;

  @override
  void initState() {
    super.initState();
    _secs = _elapsed();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _secs = _elapsed());
    });
  }

  int _elapsed() {
    final s = widget.startedAt;
    if (s == null) return 0;
    return DateTime.now().difference(s).inSeconds;
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.steps > 0
        ? 'Myosa sedang bekerja · ${widget.steps} langkah'
        : 'Myosa sedang berpikir…';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Row(
        children: [
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
                strokeWidth: 1.8, color: Ag.violet.withOpacity(.9)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: Ag.dim),
            ),
          ),
          if (_secs > 0)
            Text('${_secs}s',
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 10, color: Ag.dimmer)),
        ],
      ),
    );
  }
}

/// Pemisah tanggal di antara pesan: "Hari ini", "Kemarin", atau tanggal.
class _DateDivider extends StatelessWidget {
  const _DateDivider({required this.date, required this.today});
  final DateTime date;
  final DateTime today;

  static const _bulan = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  String get label {
    final d = today.difference(date).inDays;
    if (d == 0) return 'Hari ini';
    if (d == 1) return 'Kemarin';
    return '${date.day} ${_bulan[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: Ag.panel,
            borderRadius: Ds.brPill,
            border: Border.all(color: Ag.line),
          ),
          child: Text(
            label,
            style: const TextStyle(
                fontSize: 10, fontWeight: FontWeight.w600, color: Ag.dimmer),
          ),
        ),
      ),
    );
  }
}


/// Chip "Cari web" ala ChatGPT: buka hasil pencarian web dan tempelkan
/// sebagai konteks ke composer (memakai tool web_search backend).
class _WebSearchChip extends StatefulWidget {
  const _WebSearchChip({required this.onPick});
  final void Function(String text) onPick;

  @override
  State<_WebSearchChip> createState() => _WebSearchChipState();
}

class _WebSearchChipState extends State<_WebSearchChip> {
  bool _on = false;
  bool _busy = false;

  Future<void> _cari() async {
    if (_busy) return;
    final q = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Cari di web', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: q,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'kata kunci…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cari')),
        ],
      ),
    );
    if (ok != true) return;
    final query = q.text.trim();
    if (query.isEmpty) return;
    setState(() => _busy = true);
    try {
      final d = await Api.instance.post('/api/websearch', {'query': query, 'n': 4, 'fetch_top': 1});
      final rows = (d['results'] as List? ?? []).map((e) => (e as Map)).toList();
      if (!mounted) return;
      final buf = StringBuffer('Gunakan hasil pencarian web berikut untuk menjawab "$query":\n');
      for (final r in rows) {
        buf.writeln('[${r['index']}] ${r['title']}\n${r['url']}\n${(r['snippet'] ?? '').toString()}');
      }
      buf.writeln('\nPertanyaan: ');
      widget.onPick(buf.toString());
      setState(() => _on = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal cari web: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const ValueKey('websearch-chip'),
      borderRadius: BorderRadius.circular(20),
      onTap: _cari,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: _on ? Ag.violet.withOpacity(.16) : Ag.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _on ? Ag.violet.withOpacity(.6) : Ag.line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (_busy)
            const SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(strokeWidth: 1.5, color: Ag.violet))
          else
            Icon(Icons.travel_explore_rounded,
                size: 14, color: _on ? Ag.violet : Ag.dim),
          const SizedBox(width: 5),
          Text(_busy ? 'Mencari…' : (_on ? 'Web aktif' : 'Cari web'),
              style: TextStyle(
                  fontSize: 11, color: _on ? Ag.violet : Ag.dim)),
        ]),
      ),
    );
  }
}


/// Chip "Link" ala ChatGPT: tempel URL -> Myosa membaca halaman (judul, situs,
/// ukuran, waktu baca, situs sumber) lalu menempelkan ringkasannya ke composer
/// supaya agent bisa menjawab berdasarkan isi tautan itu.
class _LinkChip extends StatefulWidget {
  const _LinkChip({required this.onPick});
  final void Function(String text) onPick;

  @override
  State<_LinkChip> createState() => _LinkChipState();
}

class _LinkChipState extends State<_LinkChip> {
  bool _busy = false;
  bool _on = false;
  String _title = '';

  Future<void> _ambil() async {
    if (_busy) return;
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Ambil info dari link', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: url,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(hintText: 'https://…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ambil')),
        ],
      ),
    );
    if (ok != true) return;
    final u = url.text.trim();
    if (u.isEmpty) return;
    setState(() => _busy = true);
    try {
      final d = await Api.instance.post('/api/link', {'url': u, 'excerpt': 1200});
      if (!mounted) return;
      if (d['ok'] != true) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Gagal membaca link: ${d['error'] ?? '-'}')));
        return;
      }
      final buf = StringBuffer('Gunakan informasi dari link berikut untuk menjawab:\n');
      buf.writeln('URL: ${d['url']}');
      buf.writeln('Judul: ${d['title'] ?? '(tidak ada)'}');
      buf.writeln('Situs: ${d['site']}');
      buf.writeln('Deskripsi: ${d['description'] ?? '(tidak ada)'}');
      buf.writeln('Konten: ${d['content_type']} · ${d['bytes']} byte · '
          '${d['words']} kata · ±${d['read_minutes']} menit baca · '
          '${d['links']} tautan · ${d['images']} gambar');
      buf.writeln('Cuplikan:\n${d['excerpt'] ?? ''}');
      buf.writeln('\nPertanyaan: ');
      widget.onPick(buf.toString());
      setState(() {
        _busy = false;
        _on = true;
        _title = (d['title'] ?? '').toString();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal ambil link: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = _busy
        ? 'Membaca…'
        : (_on ? 'Link siap' : 'Link');
    return Tooltip(
      message: _on && _title.isNotEmpty ? _title : 'Ambil info dari link',
      child: InkWell(
        key: const ValueKey('link-chip'),
        borderRadius: BorderRadius.circular(20),
        onTap: _ambil,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _on ? Ag.violet.withOpacity(.16) : Ag.panel,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _on ? Ag.violet.withOpacity(.6) : Ag.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (_busy)
              const SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: Ag.violet))
            else
              Icon(Icons.link_rounded, size: 14, color: _on ? Ag.violet : Ag.dim),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11, color: _on ? Ag.violet : Ag.dim)),
          ]),
        ),
      ),
    );
  }
}
