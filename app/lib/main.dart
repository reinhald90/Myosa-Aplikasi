import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'agent_models.dart';
import 'agent_screen.dart';
import 'about_screen.dart';
import 'api.dart';
import 'chat_controller.dart';
import 'chat_mode.dart';
import 'chat_history_screen.dart';
import 'chat_screen.dart';
import 'device_screen.dart';
import 'device_service.dart';
import 'failover.dart';
import 'files_screen.dart';
import 'features_v300.dart';
import 'projects_v400.dart';
import 'connectors_v700.dart';
import 'cache_screen_v820.dart';
import 'insight_screen_v820.dart';
import 'templates_screen_v820.dart';
import 'search_all_screen_v820.dart';
import 'snapshot_screen_v820.dart';
import 'webbrowse_screen_v820.dart';
import 'research_screen_v830.dart';
import 'knowledge_screen_v830.dart';
import 'compare_screen_v830.dart';
import 'history_models.dart';
import 'models.dart';
import 'myosa_drawer.dart';
import 'notif_service.dart';
import 'provider_screen.dart';
import 'secondary_screen.dart';
import 'settings_screen.dart';
import 'splash_screen.dart';
import 'terminal_screen.dart';
import 'theme.dart';
import 'vps_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Notifikasi lokal (aman gagal di platform tanpa dukungan).
  NotifService.instance.init();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Ag.bgRaised,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const MyosaApp());
}

class MyosaApp extends StatelessWidget {
  const MyosaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Myosa',
      debugShowCheckedModeBanner: false,
      theme: Ag.theme(),
      home: const RootShell(),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final _chat = ChatController();
  final _device = DeviceService();
  final _scaffold = GlobalKey<ScaffoldState>();

  bool _siap = false;
  String _memuat = 'Menyiapkan…';
  String _workdir = '';

  /// Layar yang sedang tampil. Chat adalah layar utama, bukan tab.
  NavTarget _view = NavTarget.newChat;

  /// Deep link: `?view=settings` (dipakai QA/screenshot dan tautan langsung).
  static NavTarget? _viewFromUri() {
    final v = Uri.base.queryParameters['view'];
    if (v == null || v.isEmpty) return null;
    const map = {
      'chat': NavTarget.newChat,
      'agent': NavTarget.agent,
      'files': NavTarget.files,
      'terminal': NavTarget.terminal,
      'phone': NavTarget.phone,
      'vps': NavTarget.vps,
      'cache': NavTarget.cache,
      'insight': NavTarget.insight,
      'templates': NavTarget.templates,
      'searchall': NavTarget.searchAll,
      'snapshot': NavTarget.snapshot,
      'webbrowse': NavTarget.webBrowse,
      'research': NavTarget.research,
      'knowledge': NavTarget.knowledge,
      'compare': NavTarget.compare,
      'server': NavTarget.vps,
      'secondary': NavTarget.secondary,
      'provider': NavTarget.provider,
      'settings': NavTarget.settings,
      'permissions': NavTarget.settings,
      'about': NavTarget.about,
    };
    return map[v.toLowerCase()];
  }

  /// Sesi percakapan aktif (dipakai backend untuk konteks + riwayat).
  String _sessionId = '';
  String _sessionTitle = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  String get _sid => _sessionId.isEmpty ? 'default' : _sessionId;

  Future<void> _init() async {
    setState(() => _memuat = 'Memuat pengaturan…');
    await Api.instance.load();
    await ChatModeStore.instance.load();
    await FailoverManager.instance.load();
    await SecondaryBackend.instance.load();

    if (Api.instance.cfg.isReady) {
      setState(() => _memuat = 'Connecting to VPS...');
      _sessionId = Api.instance.cfg.sessionId;

      // Pakai percakapan terakhir dari backend bila ada.
      try {
        final rows = await HistoryApi.instance.list();
        if (rows.isNotEmpty) {
          _sessionId = rows.first.id;
          _sessionTitle = rows.first.title;
        } else {
          _sessionId = await HistoryApi.instance.create();
        }
        await Api.instance.saveConnection(sessionId: _sessionId);
      } catch (_) {
        // biarkan; chat baru dibuat saat pesan pertama dikirim
      }

      setState(() => _memuat = 'Authenticating...');
      await _chat.connect();
      setState(() => _memuat = 'Loading conversations...');
      try {
        await AgentSettings.instance.load(sessionId: _sid);
      } catch (_) {}

      _device.refreshStatus();
      _device.connect();
      _device.addListener(_onDevice);
      _chat.addListener(_onChat);

      FailoverManager.instance.canSwitch = _canSwitchBackend;
      FailoverManager.instance.onSwitched = _reconnectAll;
      FailoverManager.instance.startMonitor();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    } else {
      setState(() => _memuat = 'Belum ada server — buka VPS Server');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      _view = NavTarget.vps;
    }

    if (mounted) {
      final deep = _viewFromUri();
      setState(() {
        _siap = true;
        if (deep != null) _view = deep;
      });
    }
  }

  /// Teruskan status kendali HP dari DeviceService ke chat (Dynamic Island).
  bool _wasBusy = false;

  void _onDevice() {
    if (!mounted) return;
    final act = _device.log.isNotEmpty ? _device.log.last : '';
    _chat.setPhoneControl(_device.controlling, action: act);
    setState(() {});
  }

  /// Giliran selesai / Stop: matikan overlay HP + island segera.
  void _onChatEnd() {
    _device.endControl();
    _chat.clearPhoneControl();
    if (mounted) setState(() {});
  }

  void _onChat() {
    if (!mounted) return;
    if (_wasBusy && !_chat.busy) _onChatEnd();
    _wasBusy = _chat.busy;
    FailoverManager.instance.busy = _chat.busy;
    if (_chat.workdir != _workdir) setState(() => _workdir = _chat.workdir);
  }

  Future<bool> _canSwitchBackend() async {
    if (_chat.busy) return false;
    for (final b in _chat.bubbles) {
      if (b.kind == BubbleKind.approval && b.pending) return false;
    }
    return true;
  }

  Future<void> _reconnectAll() async {
    await _chat.connect();
    _device.disconnect();
    _device.connect();
    try {
      await AgentSettings.instance.load(sessionId: _sid);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _device.removeListener(_onDevice);
    _chat.removeListener(_onChat);
    _chat.dispose();
    _device.dispose();
    FailoverManager.instance.stopMonitor();
    super.dispose();
  }

  Future<void> _newChat() async {
    try {
      final id = await HistoryApi.instance.create();
      await Api.instance.saveConnection(sessionId: id);
      setState(() {
        _sessionId = id;
        _sessionTitle = 'Percakapan baru';
        _view = NavTarget.newChat;
      });
      await _chat.connect();
      await _chat.reset();
    } catch (e) {
      _snack('Gagal buat percakapan: $e');
    }
  }

  Future<void> _openSession(String id) async {
    try {
      final det = await HistoryApi.instance.open(id);
      await Api.instance.saveConnection(sessionId: id);
      setState(() {
        _sessionId = id;
        _sessionTitle = (det['title'] ?? 'Percakapan').toString();
        _view = NavTarget.newChat;
      });
      await _chat.connect();
      await _chat.reset();
      final msgs = (det['messages'] as List? ?? []);
      _chat.loadHistory(msgs
          .map((m) => ChatMessage.fromJson((m as Map).cast<String, dynamic>()))
          .toList());
      try {
        await AgentSettings.instance.load(sessionId: id);
      } catch (_) {}
    } catch (e) {
      _snack('Gagal buka percakapan: $e');
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _navigate(NavTarget t) async {
    switch (t) {
      case NavTarget.newChat:
        await _newChat();
        break;
      case NavTarget.chatHistory:
      case NavTarget.search:
        // Riwayat percakapan dibuka sebagai layar penuh (bisa dicari).
        setState(() => _view = NavTarget.chatHistory);
        break;
      case NavTarget.tools:
        setState(() => _view = NavTarget.agent);
        break;
      case NavTarget.backendStatus:
        setState(() => _view = NavTarget.vps);
        break;
      case NavTarget.settings:
        setState(() => _view = NavTarget.settings);
        break;
      case NavTarget.permissions:
        setState(() => _view = NavTarget.settings);
        break;
      default:
        setState(() => _view = t);
    }
  }

  /// Judul header untuk layar non-chat.
  String _titleOf(NavTarget t) => switch (t) {
        NavTarget.agent => 'Agent',
        NavTarget.chatHistory => 'Chat History',
        NavTarget.files => 'Files',
        NavTarget.terminal => 'Terminal',
        NavTarget.phone => 'Phone Control',
        NavTarget.vps => 'VPS Server',
        NavTarget.secondary => 'Secondary Backend',
        NavTarget.provider => 'Provider & Models',
        NavTarget.settings => 'Settings & Permissions',
        NavTarget.about => 'About Myosa',
        NavTarget.cache => 'Cache',
        NavTarget.insight => 'Insight',
        NavTarget.templates => 'Template Prompt',
        NavTarget.searchAll => 'Pencarian Global',
        NavTarget.snapshot => 'Snapshot',
        NavTarget.webBrowse => 'Browser Web',
        NavTarget.research => 'Deep Research',
        NavTarget.knowledge => 'Perpustakaan Pengetahuan',
        NavTarget.compare => 'Bandingkan Model',
        _ => 'Myosa',
      };

  @override
  Widget build(BuildContext context) {
    if (!_siap) return SplashScreen(status: _memuat);

    final isChat = _view == NavTarget.newChat;

    // Layar penuh: tidak ada sidebar permanen maupun bottom nav.
    // Semua navigasi (Chat, Agent, Files, Term, Phone + riwayat) ada di
    // Navigation Drawer yang muncul lewat swipe tepi kiri atau tombol menu.
    return Scaffold(
      key: _scaffold,
      backgroundColor: Ag.bg,
      // Swipe dari tepi kiri (default 20px) + geser ke kiri untuk menutup.
      drawerEnableOpenDragGesture: true,
      drawerEdgeDragWidth: 28,
      drawer: MyosaDrawer(
        onNavigate: _navigate,
        onOpenSession: _openSession,
        activeSessionId: _sid,
        currentTitle: _sessionTitle,
        activeTarget: _view,
      ),
      body: isChat
          ? SafeArea(bottom: false, child: _chatView())
          : SafeArea(child: _paneView()),
    );
  }

  Widget _chatView() {
    return ChatScreen(
      controller: _chat,
      onOpenDrawer: () => _scaffold.currentState?.openDrawer(),
      onSessionChanged: _newChat,
      activeSessionId: _sid,
    );
  }

  Widget _paneView() {
    final body = switch (_view) {
      NavTarget.agent => AgentScreen(sessionId: () => _sid),
      NavTarget.chatHistory => ChatHistoryScreen(
          onOpen: _openSession,
          activeSessionId: _sid,
        ),
      NavTarget.files => FilesScreen(getSessionId: () => _sid),
      NavTarget.terminal => TerminalScreen(
          getSessionId: () => _sid,
          onWorkdirChanged: (p) => setState(() => _workdir = p),
        ),
      NavTarget.phone => DeviceScreen(service: _device),
      NavTarget.provider => ProviderScreen(onModelChanged: () => setState(() {})),
      NavTarget.features => FeaturesScreen(sessionId: _sid),
      NavTarget.projects => ProjectsScreen(onOpenSession: (id) => _openSession(id)),
      NavTarget.connectors => const ConnectorsScreen(),
      NavTarget.cache => const CacheScreen(),
      NavTarget.insight => const InsightScreen(),
      NavTarget.templates => const TemplatesScreen(),
      NavTarget.searchAll =>
        SearchAllScreen(onOpenSession: (id) => _openSession(id)),
      NavTarget.snapshot => const SnapshotScreen(),
      NavTarget.webBrowse => const WebBrowseScreen(),
      NavTarget.research => const ResearchScreen(),
      NavTarget.knowledge => const KnowledgeScreen(),
      NavTarget.compare => const CompareScreen(),
      NavTarget.secondary => const SecondaryScreen(),
      NavTarget.settings => const SettingsScreen(),
      NavTarget.about => const AboutScreen(),
      _ => VpsScreen(controller: _chat, onChanged: () => setState(() {})),
    };

    return Column(
      children: [
        _PaneHeader(
          title: _titleOf(_view),
          onBack: () => setState(() => _view = NavTarget.newChat),
          onMenu: () => _scaffold.currentState?.openDrawer(),
        ),
        Expanded(child: body),
      ],
    );
  }
}

/// Header layar non-chat: tombol menu (drawer) + kembali + judul.
class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.title,
    required this.onBack,
    required this.onMenu,
  });

  final String title;
  final VoidCallback onBack;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            IconButton(
              onPressed: onMenu,
              icon: const Icon(Icons.menu_rounded, size: 21),
              color: Ag.dim,
              tooltip: 'Menu',
              splashRadius: 18,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
            ),
            IconButton(
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 19),
              color: Ag.dim,
              tooltip: 'Kembali ke chat',
              splashRadius: 18,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: Ag.text)),
            ),
            Image.asset('assets/img/myosa_logo.png',
                width: 20, filterQuality: FilterQuality.medium),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}
