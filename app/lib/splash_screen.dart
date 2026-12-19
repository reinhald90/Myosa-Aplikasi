import 'package:flutter/material.dart';

import 'theme.dart';

/// Layar pembuka: logo resmi Myosa, nama, dan status nyata dari proses init.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.status});
  final String status;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ag.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/img/myosa_logo.png',
              width: 132,
              filterQuality: FilterQuality.high,
            ),
            const SizedBox(height: 14),
            const Text(
              'MYOSA AGENT',
              style: TextStyle(
                fontFamily: Ag.mono,
                fontSize: 11,
                letterSpacing: 3.4,
                fontWeight: FontWeight.w600,
                color: Ag.dim,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 120,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: const LinearProgressIndicator(
                  minHeight: 2,
                  backgroundColor: Ag.line,
                  valueColor: AlwaysStoppedAnimation(Ag.violet),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.status,
              style: const TextStyle(fontFamily: Ag.mono, fontSize: 10.5, color: Ag.dimmer),
            ),
          ],
        ),
      ),
    );
  }
}
