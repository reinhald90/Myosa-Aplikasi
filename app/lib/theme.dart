import 'package:flutter/material.dart';

/// Palet IDE-style: charcoal padat, aksen violet terbatas, garis tipis.
class Ag {
  // permukaan (kontras halus, bukan gradien)
  static const bg = Color(0xFF17181A);
  static const bgRaised = Color(0xFF1C1D20);
  static const panel = Color(0xFF1E1F23);
  static const panelHi = Color(0xFF25272C);
  static const field = Color(0xFF141517);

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
