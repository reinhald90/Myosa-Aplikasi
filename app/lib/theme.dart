import 'dart:ui';
import 'package:flutter/material.dart';

/// Palet "Antigravity" — gelap dalam, aksen violet→cyan, kaca halus.
class Ag {
  // lapisan latar
  static const bg = Color(0xFF07070C);
  static const bgRaised = Color(0xFF0C0C13);
  static const panel = Color(0xFF12121B);
  static const panelHi = Color(0xFF1A1A25);
  static const field = Color(0xFF0F0F17);

  // garis
  static const line = Color(0xFF23232F);
  static const lineHi = Color(0xFF34344A);

  // teks
  static const text = Color(0xFFECEBF3);
  static const dim = Color(0xFF9C9BB0);
  static const dimmer = Color(0xFF6B6A83);

  // aksen
  static const violet = Color(0xFF8B5CF6);
  static const cyan = Color(0xFF22D3EE);
  static const accent = violet;
  static const accentSoft = Color(0xFF5B3FB0);
  static const sage = Color(0xFF34D399);
  static const clay = Color(0xFFFBBF24);
  static const danger = Color(0xFFF87171);

  static const grad = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFA78BFA), Color(0xFF22D3EE)],
  );

  static const gradSoft = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x338B5CF6), Color(0x2222D3EE)],
  );

  static Color riskColor(String risk) => switch (risk) {
        'high' => danger,
        'medium' => clay,
        _ => sage,
      };

  /// Cahaya lembut di belakang elemen aktif (bukan neon tajam).
  static List<BoxShadow> glow(Color c, {double blur = 18, double y = 6}) => [
        BoxShadow(color: c.withOpacity(.28), blurRadius: blur, offset: Offset(0, y)),
      ];

  static ThemeData theme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        secondary: cyan,
        surface: panel,
        onSurface: text,
        error: danger,
        outline: line,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: text,
        displayColor: text,
        fontFamily: 'Roboto',
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: const TextStyle(color: dimmer, fontSize: 13.5),
        labelStyle: const TextStyle(color: dim, fontSize: 12.5),
        floatingLabelStyle: const TextStyle(color: accent, fontSize: 12.5),
        border: _border(line),
        enabledBorder: _border(line),
        focusedBorder: _border(accent, width: 1.4),
        errorBorder: _border(danger),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: panelHi,
        contentTextStyle: const TextStyle(color: text, fontSize: 12.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: line),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: text,
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
    );
  }

  static OutlineInputBorder _border(Color c, {double width = 1}) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: width),
      );
}

/// Panel kaca: blur tipis + bingkai terang di atas, sudut besar.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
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
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: (raised ? Ag.panelHi : Ag.panel).withOpacity(.86),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accentBorder ? Ag.accentSoft : Ag.line,
              width: accentBorder ? 1.2 : 1,
            ),
          ),
          child: child,
        ),
      ),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: body,
      ),
    );
  }
}

/// Judul bagian dengan garis pemisah halus.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.icon});
  final String text;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: Ag.dimmer),
            const SizedBox(width: 7),
          ],
          Text(
            text.toUpperCase(),
            style: const TextStyle(
              color: Ag.dim,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(child: Divider(color: Ag.line, height: 1)),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// Tombol utama: gradien violet→cyan untuk aksen, ghost untuk sekunder.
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
    final gradient = switch (tone) {
      BtnTone.accent => Ag.grad,
      BtnTone.danger => const LinearGradient(colors: [Color(0xFFF87171), Color(0xFFE05252)]),
      BtnTone.ghost => null,
    };
    final fg = tone == BtnTone.ghost ? Ag.text : Colors.white;
    return SizedBox(
      width: expand ? double.infinity : null,
      height: 48,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            color: tone == BtnTone.ghost ? Colors.transparent : null,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: tone == BtnTone.ghost ? Ag.lineHi : Colors.white12),
            boxShadow: gradient == null ? null : Ag.glow(Ag.violet, blur: 22, y: 8),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: busy ? null : onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                child: busy
                    ? SizedBox(
                        width: 17, height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: 18, color: fg),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            label,
                            style: TextStyle(
                              color: fg,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .2,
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

/// Baris data label–nilai untuk panel status.
class StatRow extends StatelessWidget {
  const StatRow(this.label, this.value, {super.key, this.valueColor});
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.5,
                color: valueColor ?? Ag.dim,
                fontFamily: 'monospace',
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lencana kecil (status / tag).
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(.13),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withOpacity(.35)),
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
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: .4,
            ),
          ),
        ],
      ),
    );
  }
}
