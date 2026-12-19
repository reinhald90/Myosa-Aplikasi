import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'chat_controller.dart';
import 'chat_screen.dart';
import 'device_screen.dart';
import 'device_service.dart';
import 'files_screen.dart';
import 'provider_screen.dart';
import 'server_screen.dart';
import 'splash_screen.dart';
import 'terminal_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
      title: 'Myosa Agent',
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
  int _tab = 0;
  bool _siap = false;
  String _memuat = 'Menyiapkan…';

  static const _judul = ['Chat', 'Berkas', 'Terminal', 'HP', 'Provider', 'Server'];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() => _memuat = 'Memuat pengaturan…');
    await Api.instance.load();

    if (Api.instance.cfg.isReady) {
      setState(() => _memuat = 'Menghubungkan ke server…');
      await _chat.connect();
      // kanal HP disambungkan paralel, tidak perlu ditunggu splash
      _device.refreshStatus();
      _device.connect();
      // beri waktu singkat agar status koneksi terlihat stabil
      await Future<void>.delayed(const Duration(milliseconds: 700));
    } else {
      setState(() => _memuat = 'Belum ada server — buka tab Server');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _tab = 5;
    }

    if (mounted) setState(() => _siap = true);
  }

  @override
  void dispose() {
    _chat.dispose();
    _device.dispose();
    super.dispose();
  }

  String _sessionId() => Api.instance.cfg.sessionId.isEmpty ? 'default' : Api.instance.cfg.sessionId;

  @override
  Widget build(BuildContext context) {
    if (!_siap) return SplashScreen(status: _memuat);

    final body = switch (_tab) {
      0 => ChatScreen(
          controller: _chat,
          onSessionChanged: () => setState(() {}),
        ),
      1 => FilesScreen(getSessionId: _sessionId),
      2 => TerminalScreen(
          getSessionId: _sessionId,
          onWorkdirChanged: (p) => setState(() {}),
        ),
      3 => DeviceScreen(service: _device),
      4 => ProviderScreen(onModelChanged: () => setState(() {})),
      _ => ServerScreen(
          controller: _chat,
          onChanged: () => setState(() {}),
        ),
    };

    return Scaffold(
      backgroundColor: Ag.bg,
      body: Stack(
        children: [
          const _AuroraBackground(),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _TitleBar(
                  title: _judul[_tab],
                  model: Api.instance.model.isEmpty ? 'model belum dipilih' : Api.instance.model,
                  connected: _chat.state == ConnState.online,
                  status: _chat.statusText,
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _NavBar(
        index: _tab,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

/// Cahaya violet & cyan lembut di latar — memberi kedalaman khas Antigravity.
class _AuroraBackground extends StatelessWidget {
  const _AuroraBackground();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Positioned(
              top: -140,
              left: -90,
              child: _Blob(color: Ag.violet.withOpacity(.22), size: 320),
            ),
            Positioned(
              bottom: -120,
              right: -110,
              child: _Blob(color: Ag.cyan.withOpacity(.14), size: 300),
            ),
          ],
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withOpacity(0)]),
      ),
    );
  }
}

/// Bilah judul gaya aplikasi desktop: nama panel + indikator status.
class _TitleBar extends StatelessWidget {
  const _TitleBar({
    required this.title,
    required this.model,
    required this.connected,
    required this.status,
  });

  final String title;
  final String model;
  final bool connected;
  final String status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 14, 12),
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(bottom: BorderSide(color: Ag.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Ag.panel,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Ag.lineHi),
            ),
            alignment: Alignment.center,
            child: const Text(
              'M',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Ag.accent),
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -.1)),
              const SizedBox(height: 1),
              Text(
                model,
                style: const TextStyle(fontSize: 10.5, color: Ag.dimmer, fontFamily: 'monospace'),
              ),
            ],
          ),
          const Spacer(),
          Tooltip(
            message: status,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: Ag.panel,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: Ag.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: connected ? Ag.sage : Ag.danger,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    connected ? 'terhubung' : 'terputus',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: connected ? Ag.sage : Ag.danger,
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
}

/// Navigasi bawah gaya tab aplikasi: ikon + label, penanda garis di atas.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.onTap});
  final int index;
  final void Function(int) onTap;

  static const _items = [
    (Icons.forum_outlined, Icons.forum, 'Chat'),
    (Icons.folder_outlined, Icons.folder, 'Berkas'),
    (Icons.terminal_outlined, Icons.terminal, 'Terminal'),
    (Icons.phone_android_outlined, Icons.phone_android, 'HP'),
    (Icons.tune_outlined, Icons.tune, 'Provider'),
    (Icons.dns_outlined, Icons.dns, 'Server'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(top: BorderSide(color: Ag.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: List.generate(_items.length, (i) {
              final aktif = i == index;
              final (iconOff, iconOn, label) = _items[i];
              return Expanded(
                child: InkWell(
                  onTap: () => onTap(i),
                  borderRadius: BorderRadius.circular(14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                        decoration: BoxDecoration(
                          gradient: aktif ? Ag.gradSoft : null,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: aktif ? Ag.violet.withOpacity(.45) : Colors.transparent,
                          ),
                        ),
                        child: Icon(
                          aktif ? iconOn : iconOff,
                          size: 20,
                          color: aktif ? Ag.violet : Ag.dimmer,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: aktif ? FontWeight.w700 : FontWeight.w500,
                          color: aktif ? Ag.text : Ag.dimmer,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
