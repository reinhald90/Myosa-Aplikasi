import 'package:flutter/material.dart';

import 'theme.dart';

/// Layar pembuka: logo, nama aplikasi, dan status memuat.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.status});
  final String status;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ag.bg,
      body: Center(
        child: FadeTransition(
          opacity: _c,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 74,
                height: 74,
                decoration: BoxDecoration(
                  color: Ag.panel,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Ag.accentSoft, width: 1.4),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'M',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: Ag.accent,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Myosa Agent',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.2,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'agent di servermu',
                style: TextStyle(fontSize: 12, color: Ag.dimmer, letterSpacing: .3),
              ),
              const SizedBox(height: 34),
              SizedBox(
                width: 130,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: const LinearProgressIndicator(
                    minHeight: 2.5,
                    backgroundColor: Ag.line,
                    valueColor: AlwaysStoppedAnimation(Ag.accent),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  widget.status,
                  key: ValueKey(widget.status),
                  style: const TextStyle(fontSize: 11.5, color: Ag.dimmer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
