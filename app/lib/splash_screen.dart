import 'package:flutter/material.dart';

import 'app_version.dart';
import 'theme.dart';

/// Layar pembuka (v8.4.0): logo resmi Myosa, nama, status nyata dari proses
/// init, dan indikator progres yang halus — tenang, tidak berisik.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.status});
  final String status;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ag.bg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Logo dengan halo lembut
                AnimatedBuilder(
                  animation: _c,
                  builder: (_, __) {
                    final t = _c.value;
                    final pulse = 0.94 + 0.06 * (t < 0.5 ? t * 2 : (1 - t) * 2);
                    return Container(
                      width: 148 * pulse,
                      height: 148 * pulse,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Ag.violet.withOpacity(0.06),
                        border: Border.all(color: Ag.violet.withOpacity(0.18)),
                      ),
                      alignment: Alignment.center,
                      child: Image.asset(
                        'assets/img/myosa_logo.png',
                        width: 112,
                        filterQuality: FilterQuality.high,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 22),
                const Text(
                  'MYOSA',
                  style: TextStyle(
                    fontSize: 22,
                    letterSpacing: 6,
                    fontWeight: FontWeight.w700,
                    color: Ag.text,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'AGENT',
                  style: TextStyle(
                    fontFamily: Ag.mono,
                    fontSize: 10,
                    letterSpacing: 4.2,
                    fontWeight: FontWeight.w600,
                    color: Ag.dim,
                  ),
                ),
                const SizedBox(height: 34),
                // Bar progres tipis yang bergerak (tidak menggantung)
                SizedBox(
                  width: 168,
                  height: 3,
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) {
                      final v = _c.value;
                      final left = (v * 1.6 - 0.4).clamp(0.0, 1.0);
                      final right = (left + 0.34).clamp(0.0, 1.0);
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: Stack(
                          children: [
                            Container(color: Ag.line),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: right - left,
                                alignment: Alignment.centerLeft,
                                child: Container(color: Ag.violet),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.status,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 10.5, color: Ag.dim),
                ),
                const SizedBox(height: 30),
                const Text(
                  'v${AppVersion.name} · build ${AppVersion.build}',
                  style: TextStyle(
                      fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
