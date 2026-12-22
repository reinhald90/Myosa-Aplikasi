import 'package:flutter/material.dart';

import 'agent_models.dart';
import 'api.dart';
import 'failover.dart';
import 'app_version.dart';
import 'design_tokens.dart';
import 'history_models.dart';
import 'theme.dart';

/// Tujuan navigasi dari drawer.
enum NavTarget {
  newChat,
  chatHistory,
  search,
  agent,
  files,
  terminal,
  phone,
  tools,
  backendStatus,
  vps,
  secondary,
  provider,
  settings,
  permissions,
  features,
  projects,
  connectors,
  cache,
  insight,
  templates,
  searchAll,
  snapshot,
  webBrowse,
  research,
  knowledge,
  compare,
  about,
}

/// Drawer navigasi tiga garis: Main / Workspace / Infrastructure / Configuration.
class MyosaDrawer extends StatefulWidget {
  const MyosaDrawer({
    super.key,
    required this.onNavigate,
    required this.activeSessionId,
    required this.onOpenSession,
    this.currentTitle = '',
    this.activeTarget = NavTarget.newChat,
  });

  final Future<void> Function(NavTarget) onNavigate;
  final Future<void> Function(String id) onOpenSession;
  final String activeSessionId;
  final String currentTitle;

  /// Layar yang sedang terbuka, dipakai untuk menyorot item menu.
  final NavTarget activeTarget;

  @override
  State<MyosaDrawer> createState() => _MyosaDrawerState();
}

class _MyosaDrawerState extends State<MyosaDrawer> {
  List<ChatSummary> _chats = [];
  bool _loading = true;
  String? _error;
  final _search = TextEditingController();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await HistoryApi.instance.list(query: _search.text.trim());
      if (!mounted) return;
      setState(() {
        _chats = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _go(NavTarget t) async {
    Navigator.of(context).pop();
    await widget.onNavigate(t);
  }

  Future<void> _delete(ChatSummary c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        title: const Text('Hapus percakapan?', style: TextStyle(fontSize: 14)),
        content: Text(
          '"${c.title}" akan dihapus permanen dari server.',
          style: const TextStyle(fontSize: 12.5, color: Ag.dim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Ag.dim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus', style: TextStyle(color: Ag.danger)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await HistoryApi.instance.delete(c.id);
      await _load();
      if (c.id == widget.activeSessionId) {
        await widget.onNavigate(NavTarget.newChat);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal hapus: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fo = FailoverManager.instance;
    final st = AgentSettings.instance;

    return Drawer(
      width: 300,
      backgroundColor: Ag.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(Ds.rXl)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // ------------------------------------------------ brand
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: Row(
                children: [
                  Image.asset('assets/img/myosa_logo.png',
                      width: 34, filterQuality: FilterQuality.medium),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Myosa Agent',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w700, color: Ag.text)),
                        Text('AI agent · VPS',
                            style: TextStyle(
                                fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: Ag.line),

            // ------------------------------------------------ daftar
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  _item(Icons.add_comment_outlined, 'New Chat', NavTarget.newChat),

                  _divider('Navigasi'),
                  _item(Icons.chat_bubble_outline, 'Chat', NavTarget.newChat),
                  _item(Icons.memory_outlined, 'Agent', NavTarget.agent),
                  _item(Icons.folder_outlined, 'Files', NavTarget.files),
                  _item(Icons.code_outlined, 'Term', NavTarget.terminal),
                  _item(Icons.phone_android_outlined, 'Phone', NavTarget.phone),
                  _item(Icons.history, 'Chat History', NavTarget.chatHistory,
                      trailing: Text('${_chats.length}',
                          style: const TextStyle(
                              fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer))),
                  _item(Icons.search, 'Search Conversations', NavTarget.search),

                  // pencarian cepat di dalam drawer
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                    child: TextField(
                      controller: _search,
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'cari percakapan…',
                        prefixIcon: const Icon(Icons.search, size: 15, color: Ag.dimmer),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 30, minHeight: 30),
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : InkWell(
                                onTap: () {
                                  _search.clear();
                                  _load();
                                },
                                child: const Icon(Icons.close, size: 14, color: Ag.dimmer),
                              ),
                      ),
                      onSubmitted: (_) => _load(),
                      onChanged: (v) {
                        setState(() => _searching = v.trim().isNotEmpty);
                      },
                    ),
                  ),

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                  strokeWidth: 1.6, color: Ag.violet)),
                          SizedBox(width: 8),
                          Text('Loading conversations...',
                              style: TextStyle(
                                  fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
                        ],
                      ),
                    )
                  else if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                      child: Text('Gagal memuat: $_error',
                          style: const TextStyle(fontSize: 10.5, color: Ag.danger)),
                    )
                  else if (_chats.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(14, 4, 14, 10),
                      child: Text('Belum ada percakapan.',
                          style: TextStyle(fontSize: 11, color: Ag.dimmer)),
                    )
                  else
                    ..._chats.take(_searching ? 20 : 5).map((c) => _chatRow(c)),

                  const SizedBox(height: 4),
                  _divider('Infrastructure'),
                  _item(Icons.monitor_heart_outlined, 'Backend Status',
                      NavTarget.backendStatus),
                  _item(Icons.dns_outlined, 'VPS Server', NavTarget.vps,
                      trailing: _chip(fo.usingSecondary ? 'SEKUNDER' : 'UTAMA',
                          color: fo.usingSecondary ? Ag.clay : Ag.sage)),
                  _item(Icons.phone_iphone, 'Secondary Backend', NavTarget.secondary),
                  _item(Icons.tune_outlined, 'Provider & Models', NavTarget.provider),
                  _item(Icons.extension_outlined, 'Fitur Baru v3',
                      NavTarget.features,
                      trailing: _chip('10', color: Ag.violet)),
                  _item(Icons.folder_special_outlined, 'Projects',
                      NavTarget.projects),
                  _item(Icons.hub_outlined, 'Konektor',
                      NavTarget.connectors),
                  _item(Icons.cleaning_services_outlined, 'Cache',
                      NavTarget.cache),
                  _item(Icons.insights_outlined, 'Insight',
                      NavTarget.insight),
                  _item(Icons.bookmark_outline, 'Template Prompt',
                      NavTarget.templates),
                  _item(Icons.manage_search, 'Pencarian Global',
                      NavTarget.searchAll),
                  _item(Icons.camera_alt_outlined, 'Snapshot',
                      NavTarget.snapshot),
                  _item(Icons.travel_explore, 'Browser Web',
                      NavTarget.webBrowse),
                  _item(Icons.science_outlined, 'Deep Research',
                      NavTarget.research),
                  _item(Icons.library_books_outlined, 'Pengetahuan',
                      NavTarget.knowledge),
                  _item(Icons.compare_arrows, 'Bandingkan Model',
                      NavTarget.compare),

                  _divider('Configuration'),
                  _item(Icons.settings_outlined, 'Settings', NavTarget.settings),
                  _item(Icons.shield_outlined, 'Permissions', NavTarget.permissions,
                      trailing: _chip('L${st.perm}')),
                  _item(Icons.info_outline, 'About Myosa', NavTarget.about),
                  const SizedBox(height: 10),
                ],
              ),
            ),

            // ------------------------------------------------ footer
            Container(height: 1, color: Ag.line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    fo.usingSecondary ? Icons.phone_android : Icons.cloud_done_outlined,
                    size: 12,
                    color: fo.usingSecondary ? Ag.clay : Ag.sage,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      fo.usingSecondary
                          ? 'backend: sekunder'
                          : 'backend: ${Uri.tryParse(Api.instance.cfg.httpBase)?.host ?? '-'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const StatusPill(
                    label: 'v${AppVersion.name}',
                    color: Ag.violet,
                    compact: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _divider(String label) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Row(
          children: [
            Text(label.toUpperCase(),
                style: const TextStyle(
                    fontSize: 9,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w600,
                    color: Ag.dimmer)),
            const SizedBox(width: 8),
            const Expanded(child: Divider(color: Ag.line, height: 1)),
          ],
        ),
      );

  Widget _item(IconData icon, String label, NavTarget target, {Widget? trailing}) {
    final active = widget.activeTarget == target;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Pressable(
        onTap: () => _go(target),
        borderRadius: Ds.brSm,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: active ? Ag.violet.withOpacity(.12) : Colors.transparent,
            borderRadius: Ds.brSm,
            border: Border.all(
              color: active ? Ag.violet.withOpacity(.28) : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: active ? Ag.violet : Ag.dim),
              const SizedBox(width: 11),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Ag.text,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    )),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, {Color color = Ag.violet}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: color.withOpacity(.12),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: color.withOpacity(.35)),
        ),
        child: Text(text,
            style: TextStyle(
                fontFamily: Ag.mono,
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: color)),
      );

  Widget _chatRow(ChatSummary c) {
    final active = c.id == widget.activeSessionId;
    return InkWell(
      onTap: () async {
        Navigator.of(context).pop();
        await widget.onOpenSession(c.id);
      },
      onLongPress: () => _delete(c),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
                color: active ? Ag.violet : Colors.transparent, width: 2),
          ),
          color: active ? Ag.panel : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(Icons.chat_bubble_outline,
                size: 13, color: active ? Ag.violet : Ag.dimmer),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5,
                          color: active ? Ag.text : Ag.dim,
                          fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
                  if (c.preview.isNotEmpty)
                    Text(c.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10, color: Ag.dimmer)),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Text(c.when,
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 8.5, color: Ag.dimmer)),
            InkWell(
              onTap: () => _delete(c),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.delete_outline, size: 13, color: Ag.dimmer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
