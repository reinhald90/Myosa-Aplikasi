import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'theme.dart';

/// Dynamic Island untuk kendali HP.
///
/// Muncul menggantung di bawah header selama Myosa mengendalikan perangkat:
/// melengkung (pill), berdenyut halus, menampilkan aksi terakhir + waktu
/// berjalan, dan bisa diketuk untuk melihat rincian. Saat tidak aktif,
/// mengecil jadi titik tipis agar tidak mengganggu.
class ControlIsland extends StatefulWidget {
  const ControlIsland({
    super.key,
    required this.active,
    this.action = '',
    this.detail = '',
    this.startedAt,
    this.onTap,
    this.busy = false,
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

  @override
  State<ControlIsland> createState() => _ControlIslandState();
}

class _ControlIslandState extends State<ControlIsland>
    with SingleTickerProviderStateMixin {
  // Dibuat di initState (bukan `late`) supaya ticker selalu punya pemilik
  // yang sah, termasuk ketika island tampil idle dan build tidak menyentuhnya.
  late AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600));
    // Animasi hanya hidup saat island tampil: menghemat baterai dan tidak
    // meninggalkan timer berjalan ketika kendali HP tidak aktif.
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
    if (a.contains('screenshot') || a.contains('capture')) return Icons.screenshot_monitor;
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
    final active = widget.active;
    return AnimatedSize(
      duration: Ds.slow,
      curve: Ds.ease,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: Ds.base,
        switchInCurve: Ds.ease,
        switchOutCurve: Ds.ease,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SizeTransition(sizeFactor: anim, axisAlignment: -1, child: child),
        ),
        child: active ? _buildActive() : const SizedBox(width: double.infinity),
      ),
    );
  }

  Widget _buildActive() {
    return Padding(
      key: const ValueKey('island-active'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Center(
        child: Pressable(
          onTap: widget.onTap,
          borderRadius: Ds.brPill,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              // denyut halus pada garis tepi
              final pulse = 0.35 + (_c.value * 0.45);
              return Container(
                constraints: const BoxConstraints(maxWidth: 360),
                padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
                decoration: BoxDecoration(
                  color: Ag.panelHi,
                  borderRadius: Ds.brPill,
                  border: Border.all(
                      color: Ag.violet.withOpacity(pulse), width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Ag.violet.withOpacity(0.10 + _c.value * 0.10),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ikon berdenyut
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Ag.violet.withOpacity(.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: Ag.violet.withOpacity(pulse)),
                      ),
                      child: Icon(_icon, size: 14, color: Ag.violet),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Flexible(
                                child: Text(
                                  'Myosa mengendalikan HP',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Ag.text),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (_elapsed.isNotEmpty)
                                Text(_elapsed,
                                    style: const TextStyle(
                                        fontFamily: Ag.mono,
                                        fontSize: 9,
                                        color: Ag.dimmer)),
                            ],
                          ),
                          if (widget.action.isNotEmpty)
                            Text(
                              widget.detail.isEmpty
                                  ? widget.action
                                  : '${widget.action} · ${widget.detail}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontFamily: Ag.mono,
                                  fontSize: 9.5,
                                  color: Ag.dimmer),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // equalizer kecil: tanda "sedang bekerja"
                    _PulseBar(controller: _c, busy: widget.busy),
                  ],
                ),
              );
            },
          ),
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
