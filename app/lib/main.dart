import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'agent_models.dart';
import 'agent_screen.dart';
import 'about_screen.dart';
import 'api.dart';
import 'chat_controller.dart';
import 'chat_history_screen.dart';
import 'chat_screen.dart';
import 'device_screen.dart';
import 'device_service.dart';
import 'failover.dart';
import 'files_screen.dart';
import 'history_models.dart';
import 'models.dart';
import 'myosa_drawer.dart';
import 'notif_service.dart';
import 'nav_rail.dart';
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
  void _onDevice() {
    if (!mounted) return;
    final act = _device.log.isNotEmpty ? _device.log.last : '';
    _chat.setPhoneControl(_device.controlling, action: act);
    setState(() {});
  }

  void _onChat() {
    if (!mounted) return;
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
        _ => 'Myosa',
      };

  @override
  Widget build(BuildContext context) {
    if (!_siap) return SplashScreen(status: _memuat);

    final isChat = _view == NavTarget.newChat;

    return Scaffold(
      key: _scaffold,
      backgroundColor: Ag.bg,
      drawer: MyosaDrawer(
        onNavigate: _navigate,
        onOpenSession: _openSession,
        activeSessionId: _sid,
        currentTitle: _sessionTitle,
        activeTarget: _view,
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final lebar = c.maxWidth >= 700;
          final isi = isChat ? _chatView() : _paneView();
          if (lebar) {
            // Layar lebar: rail di kiri.
            return SafeArea(
              bottom: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IconRail(
                    active: _view,
                    online: _chat.state == ConnState.online,
                    onTap: (t) => setState(() => _view = t),
                    onOpenDrawer: () => _scaffold.currentState?.openDrawer(),
                  ),
                  Expanded(child: isi),
                ],
              ),
            );
          }
          // Ponsel: chat mendapat seluruh lebar, navigasi di bawah.
          return SafeArea(
            bottom: false,
            child: Column(
              children: [
                Expanded(child: isi),
                AppBottomNav(
                  active: _view,
                  onTap: (t) => setState(() => _view = t),
                ),
              ],
            ),
          );
        },
      ),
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
        ),
        Expanded(child: body),
      ],
    );
  }
}

/// Header layar non-chat: tombol kembali + judul (menu sudah ada di rail).
class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.title,
    required this.onBack,
  });

  final String title;
  final VoidCallback onBack;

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
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back, size: 18),
            color: Ag.dim,
            tooltip: 'Kembali ke chat',
            splashRadius: 18,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
          const SizedBox(width: 2),
          Text(title,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: Ag.text)),
          const Spacer(),
          Image.asset('assets/img/myosa_logo.png',
              width: 18, filterQuality: FilterQuality.medium),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}
