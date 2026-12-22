import 'package:flutter/material.dart';

import 'theme.dart';

/// Penanda status tool Myosa (v8.1.0) — menggantikan emoji `⏺` dengan
/// logo Myosa sendiri, dan garis keluaran memakai garis tipis (bukan `⎿`).
///
/// Bentuk rapi & konsisten:
///   [logo]  Bash(ls -la)            ← baris perintah
///     │  total 12                   ← keluaran (garis tipis vertikal)
class MyosaToolBullet extends StatefulWidget {
  const MyosaToolBullet({
    super.key,
    required this.pending,
    required this.tone,
    this.size = 14,
  });

  final bool pending;
  final Color tone;
  final double size;

  @override
  State<MyosaToolBullet> createState() => _MyosaToolBulletState();
}

class _MyosaToolBulletState extends State<MyosaToolBullet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (widget.pending) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant MyosaToolBullet old) {
    super.didUpdateWidget(old);
    if (widget.pending && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.pending && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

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
        final op = widget.pending ? 0.45 + _c.value * 0.55 : 1.0;
        return Opacity(
          opacity: op,
          child: Container(
            key: const ValueKey('myosa-tool-bullet'),
            width: widget.size,
            height: widget.size,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              color: Ag.panel,
              shape: BoxShape.circle,
              border: Border.all(color: widget.tone.withOpacity(.7), width: 1),
            ),
            child: Image.asset('assets/img/myosa_logo.png',
                filterQuality: FilterQuality.medium),
          ),
        );
      },
    );
  }
}

/// Garis keluaran tipis (pengganti `⎿`): satu garis vertikal setinggi isi.
class MyosaOutputGutter extends StatelessWidget {
  const MyosaOutputGutter({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // IntrinsicHeight membatasi tinggi garis mengikuti isi (bukan infinite).
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 1.5,
            margin: const EdgeInsets.only(right: 8, top: 2, bottom: 2),
            color: color ?? Ag.line,
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
