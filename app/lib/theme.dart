import 'package:flutter/material.dart';
import 'design_tokens.dart';

/// Palet IDE-style: charcoal padat, aksen violet terbatas, garis tipis.
class Ag {
  // permukaan (kontras halus, bukan gradien)
  // v2.0.0: latar utama #121214 dan kartu/kapsul #1E1E22 ala aplikasi AI modern.
  static const bg = Color(0xFF121214);
  static const bgRaised = Color(0xFF18181B);
  static const panel = Color(0xFF1E1E22);
  static const panelHi = Color(0xFF26262B);
  static const field = Color(0xFF1E1E22);

  // warna lama dipertahankan agar pemanggil lama tetap kompilasi.
  static const bgLegacy = Color(0xFF17181A);
  static const card = panel; // kartu & kapsul input
  static const composer = panel;

  // garis tipis
  static const line = Color(0xFF2C2E34);
  static const lineHi = Color(0xFF3A3D45);

  // teks
  static const text = Color(0xFFE4E4E6);
  static const dim = Color(0xFF9BA0A8);
  static const dimmer = Color(0xFF6B7079);

  // aksen (dipakai hemat: state aktif + aksi penting)
  static const violet = Color(0xFF7C6CF0);

  // Balon chat: user memakai aksen lembut, agent memakai panel netral.
  static const bubbleUser = Color(0xFF2F2A4A);
  static const bubbleAgent = Color(0xFF202126);
  static const cyan = Color(0xFF6BA8C4);
  static const accent = violet;
  static const accentSoft = Color(0xFF4B4170);
  static const sage = Color(0xFF4FA37A);
  static const clay = Color(0xFFB4903F);
  static const danger = Color(0xFFB4574F);

  // dulu gradien; sekarang aksen rata supaya tidak ada efek dekoratif
  static const grad = LinearGradient(colors: [violet, violet]);
  static const gradSoft = LinearGradient(colors: [panelHi, panelHi]);

  static const mono = 'monospace';

  static Color riskColor(String risk) => switch (risk) {
        'high' => danger,
        'medium' => clay,
        _ => sage,
      };

  /// Tanpa glow. Dipertahankan agar pemanggil lama tetap kompilasi.
  static List<BoxShadow> glow(Color c, {double blur = 0, double y = 0}) => const [];

  static ThemeData theme() {
    final base = ThemeData.dark(useMaterial3: true);
    const radius = BorderRadius.all(Radius.circular(6));
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        secondary: violet,
        surface: panel,
        onSurface: text,
        error: danger,
        outline: line,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: text,
        displayColor: text,
        fontFamily: 'Inter',
        fontFamilyFallback: const ['Roboto', 'sans-serif'],
      ).copyWith(
        bodyLarge: const TextStyle(fontFamily: 'Inter', 
            fontSize: 14.5, height: 1.6, color: text, letterSpacing: -0.1),
        bodyMedium: const TextStyle(fontFamily: 'Inter', 
            fontSize: 14, height: 1.58, color: text, letterSpacing: -0.1),
        bodySmall: const TextStyle(fontFamily: 'Inter', fontSize: 12, height: 1.45, color: dim),
        titleMedium: const TextStyle(fontFamily: 'Inter', 
            fontSize: 14.5, fontWeight: FontWeight.w600, color: text,
            letterSpacing: -0.2),
        titleSmall: const TextStyle(fontFamily: 'Inter', 
            fontSize: 12.5, fontWeight: FontWeight.w600, color: text),
        labelSmall: const TextStyle(fontFamily: 'Inter', 
            fontSize: 10.5, fontWeight: FontWeight.w500, color: dimmer,
            letterSpacing: .2),
      ),
      splashFactory: NoSplash.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: bgRaised,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: text),
      ),
      iconTheme: const IconThemeData(color: dim, size: 18),
      dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        hintStyle: const TextStyle(color: dimmer, fontSize: 13),
        labelStyle: const TextStyle(color: dim, fontSize: 12),
        floatingLabelStyle: const TextStyle(color: violet, fontSize: 12),
        border: _border(line),
        enabledBorder: _border(line),
        focusedBorder: _border(violet),
        errorBorder: _border(danger),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: panelHi,
        contentTextStyle: TextStyle(color: text, fontSize: 12.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius, side: BorderSide(color: line)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: text,
          textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          shape: const RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(8))),
      ),
    );
  }

  static OutlineInputBorder _border(Color c) => OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        borderSide: BorderSide(color: c, width: 1),
      );
}

/// Panel datar: warna permukaan + garis 1px. Tanpa blur, tanpa sudut besar.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.accentBorder = false,
    this.raised = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool accentBorder;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: raised ? Ag.panelHi : Ag.panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: accentBorder ? Ag.accentSoft : Ag.line, width: 1),
      ),
      child: child,
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: body,
      ),
    );
  }
}

/// Label bagian: huruf kecil renggang + garis pemisah.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.icon});
  final String text;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: Ag.dimmer),
            const SizedBox(width: 6),
          ],
          Text(
            text.toUpperCase(),
            style: const TextStyle(
              color: Ag.dim,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(child: Divider(color: Ag.line, height: 1)),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Tombol utama: violet rata (accent), ghost bergaris, danger.
class SolidButton extends StatelessWidget {
  const SolidButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
    this.expand = false,
    this.tone = BtnTone.accent,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final bool expand;
  final BtnTone tone;

  @override
  Widget build(BuildContext context) {
    final bg = switch (tone) {
      BtnTone.accent => Ag.violet,
      BtnTone.danger => Ag.danger,
      BtnTone.ghost => Colors.transparent,
    };
    final fg = tone == BtnTone.ghost ? Ag.text : Colors.white;
    return SizedBox(
      width: expand ? double.infinity : null,
      height: 40,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: Ink(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: tone == BtnTone.ghost ? Ag.lineHi : Colors.transparent),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: busy ? null : onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                child: busy
                    ? SizedBox(
                        width: 15, height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 16, color: fg),
                            const SizedBox(width: 7),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum BtnTone { accent, ghost, danger }

/// Baris label–nilai bergaya panel properti IDE.
class StatRow extends StatelessWidget {
  const StatRow(this.label, this.value, {super.key, this.valueColor});
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                color: valueColor ?? Ag.dim,
                fontFamily: Ag.mono,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lencana status kecil, kotak, tanpa glow.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(.10),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withOpacity(.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: color,
              letterSpacing: .3,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pil status kecil: titik berwarna + teks mono. Dipakai di header chat,
/// drawer, dan About. Radius penuh (pill) supaya terasa lebih lembut dari Tag.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.compact = false,
    this.icon,
  });

  final String label;
  final Color color;
  final bool compact;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: compact ? 2 : 3),
      decoration: BoxDecoration(
        color: color.withOpacity(.10),
        borderRadius: Ds.brPill,
        border: Border.all(color: color.withOpacity(.28), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 9, color: color)
          else
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: Ag.mono,
                fontSize: compact ? 8.5 : 9.5,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: color,
                letterSpacing: .2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar agen: logo resmi di dalam lingkaran bergaris tipis.
class MyosaAvatar extends StatelessWidget {
  const MyosaAvatar({super.key, this.size = 28, this.active = false});

  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .13),
      decoration: BoxDecoration(
        color: Ag.panelHi,
        shape: BoxShape.circle,
        border: Border.all(
          color: active ? Ag.violet.withOpacity(.7) : Ag.lineHi,
          width: 1,
        ),
      ),
      child: Image.asset('assets/img/myosa_logo.png',
          filterQuality: FilterQuality.medium),
    );
  }
}

/// Kartu saran aksi untuk layar kosong / onboarding.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Ag.panel,
        borderRadius: Ds.brMd,
        border: Border.all(color: Ag.line, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Ag.violet.withOpacity(.10),
              borderRadius: Ds.brSm,
              border: Border.all(color: Ag.violet.withOpacity(.26)),
            ),
            child: Icon(icon, size: 15, color: Ag.violet),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600, color: Ag.text)),
                const SizedBox(height: 2),
                Text(subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Ag.dimmer, height: 1.35)),
              ],
            ),
          ),
          const Icon(Icons.arrow_outward_rounded, size: 14, color: Ag.dimmer),
        ],
      ),
    );
    return Pressable(onTap: onTap, borderRadius: Ds.brMd, child: card);
  }
}

/// Pembungkus sentuh: sedikit mengecil saat ditekan (umpan balik halus)
/// dan tetap aman untuk widget tanpa onTap.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = Ds.brSm,
    this.scale = .985,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (!mounted || _down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      behavior: HitTestBehavior.opaque,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Ds.fast,
        curve: Ds.ease,
        child: widget.child,
      ),
    );
  }
}

/// Animasi masuk: naik tipis + memudar. Dipakai untuk pesan dan kartu.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = 10,
  });

  final Widget child;
  final Duration delay;
  final double offset;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Ds.base + delay,
      curve: Ds.ease,
      builder: (_, t, c) {
        final v = ((t * (Ds.base.inMilliseconds + delay.inMilliseconds) -
                    delay.inMilliseconds) /
                Ds.base.inMilliseconds)
            .clamp(0.0, 1.0);
        return Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, offset * (1 - v)), child: c),
        );
      },
      child: child,
    );
  }
}

/// Garis pemisah halus dengan label opsional di tengah.
class SoftDivider extends StatelessWidget {
  const SoftDivider({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (label == null) {
      return Container(height: 1, color: Ag.line);
    }
    return Row(
      children: [
        const Expanded(child: Divider(color: Ag.line, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(label!.toUpperCase(),
              style: const TextStyle(
                  fontSize: 9, letterSpacing: 1, color: Ag.dimmer,
                  fontWeight: FontWeight.w600)),
        ),
        const Expanded(child: Divider(color: Ag.line, height: 1)),
      ],
    );
  }
}
