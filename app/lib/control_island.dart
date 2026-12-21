import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'theme.dart';

/// Dynamic Island kendali HP — versi panjang.
///
/// Bentuknya memanjang penuh di bawah header (bukan pill sempit), memuat:
/// ikon aksi, judul + aksi terakhir, durasi berjalan, riwayat aksi terakhir
/// (maks 3), dan indikator aktivitas. Bisa diketuk untuk membuka rincian.
/// Saat tidak aktif, island hilang sama sekali.
class ControlIsland extends StatefulWidget {
  const ControlIsland({
    super.key,
    required this.active,
    this.action = '',
    this.detail = '',
    this.startedAt,
    this.onTap,
    this.busy = false,
    this.history = const [],
  });

  final bool active;

  /// Aksi terakhir, mis. "tap" / "input_text" / "screenshot".
  final String action;

  /// Detail singkat, mis. koordinat atau teks.
  final String detail;

  /// Kapan kendali dimulai (untuk durasi).
  final DateTime? startedAt;

  final VoidCallback? onTap;
  final bool busy;

  /// Riwayat aksi terakhir (terbaru dulu), ditampilkan sebagai chip.
  final List<String> history;

  @override
  State<ControlIsland> createState() => _ControlIslandState();
}

class _ControlIslandState extends State<ControlIsland>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600));
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant ControlIsland old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String get _elapsed {
    final t = widget.startedAt;
    if (t == null) return '';
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 60) return '${s}s';
    return '${s ~/ 60}m ${s % 60}s';
  }

  IconData get _icon {
    final a = widget.action.toLowerCase();
    if (a.contains('screenshot') || a.contains('capture')) {
      return Icons.screenshot_monitor;
    }
    if (a.contains('tap') || a.contains('press')) return Icons.touch_app_outlined;
    if (a.contains('swipe') || a.contains('scroll')) return Icons.swipe_outlined;
    if (a.contains('text') || a.contains('input') || a.contains('key')) {
      return Icons.keyboard_alt_outlined;
    }
    if (a.contains('open')) return Icons.open_in_new_rounded;
    if (a.contains('dump')) return Icons.account_tree_outlined;
    return Icons.phone_android_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: Ds.slow,
      curve: Ds.ease,
      alignment: Alignment.topCenter,
      child: widget.active ? _buildActive() : const SizedBox(width: double.infinity),
    );
  }

  Widget _buildActive() {
    final detail = widget.detail;
    return Padding(
      key: const ValueKey('island-active'),
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Pressable(
        onTap: () {
          setState(() => _open = !_open);
          widget.onTap?.call();
        },
        borderRadius: Ds.brLg,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final pulse = 0.30 + (_c.value * 0.40);
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Ag.panelHi,
                borderRadius: BorderRadius.circular(Ds.rXl),
                border: Border.all(color: Ag.violet.withOpacity(pulse)),
                boxShadow: [
                  BoxShadow(
                    color: Ag.violet.withOpacity(0.08 + _c.value * 0.10),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ------------------------------------------------ baris utama
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: Ag.violet.withOpacity(.16),
                          shape: BoxShape.circle,
                          border: Border.all(color: Ag.violet.withOpacity(pulse)),
                        ),
                        child: Icon(_icon, size: 15, color: Ag.violet),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Myosa mengendalikan HP',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Ag.text),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.action.isEmpty
                                  ? 'menunggu perintah…'
                                  : (detail.isEmpty
                                      ? widget.action
                                      : '${widget.action} · $detail'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontFamily: Ag.mono,
                                  fontSize: 10,
                                  color: Ag.dimmer),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_elapsed.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Ag.violet.withOpacity(.10),
                            borderRadius: Ds.brPill,
                          ),
                          child: Text(
                            _elapsed,
                            style: const TextStyle(
                                fontFamily: Ag.mono,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Ag.violet),
                          ),
                        ),
                      const SizedBox(width: 8),
                      _PulseBar(controller: _c, busy: widget.busy),
                    ],
                  ),

                  // ------------------------------------------------ riwayat
                  if (widget.history.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    SizedBox(
                      height: 24,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.history.length > 4
                            ? 4
                            : widget.history.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, i) {
                          final h = widget.history[i];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Ag.panel,
                              borderRadius: Ds.brPill,
                              border: Border.all(color: Ag.line),
                            ),
                            child: Center(
                              child: Text(
                                h,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontFamily: Ag.mono,
                                    fontSize: 9,
                                    color: Ag.dimmer),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],

                  // ------------------------------------------------ rincian
                  if (_open) ...[
                    const SizedBox(height: 9),
                    Divider(color: Ag.violet.withOpacity(.18), height: 1),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(Icons.timer_outlined,
                            size: 13, color: Ag.dimmer),
                        const SizedBox(width: 6),
                        Text(
                          _elapsed.isEmpty
                              ? 'kendali aktif'
                              : 'aktif $_elapsed · ketuk untuk tutup',
                          style: const TextStyle(
                              fontSize: 10.5, color: Ag.dimmer),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Tiga batang berdenyut seperti indikator aktivitas.
class _PulseBar extends StatelessWidget {
  const _PulseBar({required this.controller, required this.busy});
  final AnimationController controller;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final v = controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = (v + i * 0.22) % 1.0;
            final h = busy ? 4 + (phase < .5 ? phase : 1 - phase) * 10 : 5.0;
            return Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Container(
                width: 2.5,
                height: h,
                decoration: BoxDecoration(
                  color: Ag.violet.withOpacity(busy ? .85 : .40),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
