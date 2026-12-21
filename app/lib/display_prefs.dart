import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferensi tampilan yang bisa diubah pengguna: skala teks.
///
/// Dipakai lewat `TextScaleScope` di atas MaterialApp agar seluruh aplikasi
/// mengikuti tanpa perlu mengubah setiap widget.
class DisplayPrefs {
  DisplayPrefs._();
  static final instance = DisplayPrefs._();

  static const _kScale = 'flutter.myosa.textScale';

  /// Nilai skala teks yang tersedia (1.0 = bawaan).
  static const List<double> scales = [0.9, 1.0, 1.1, 1.25, 1.4];

  double _scale = 1.0;
  bool _loaded = false;

  double get scale => _scale;
  bool get loaded => _loaded;

  String get label {
    final pct = (_scale * 100).round();
    return pct == 100 ? 'normal' : '$pct%';
  }

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final v = p.getDouble(_kScale);
    _scale = (v == null || v < 0.5 || v > 2.0) ? 1.0 : v;
    _loaded = true;
  }

  Future<void> setScale(double v) async {
    _scale = v.clamp(0.8, 1.6);
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    await p.setDouble(_kScale, _scale);
  }
}

/// Menyediakan skala teks ke seluruh widget di bawahnya.
class TextScaleScope extends StatefulWidget {
  const TextScaleScope({super.key, required this.child});

  final Widget child;

  @override
  State<TextScaleScope> createState() => TextScaleScopeState();

  /// Naik/turun satu langkah skala. Dipanggil dari pengaturan atau gestur.
  static TextScaleScopeState? of(BuildContext context) =>
      context.findAncestorStateOfType<TextScaleScopeState>();
}

class TextScaleScopeState extends State<TextScaleScope> {
  double _scale = DisplayPrefs.instance.scale;

  @override
  void initState() {
    super.initState();
    DisplayPrefs.instance.load().then((_) {
      if (!mounted) return;
      setState(() => _scale = DisplayPrefs.instance.scale);
    });
  }

  Future<void> setScale(double v) async {
    await DisplayPrefs.instance.setScale(v);
    if (!mounted) return;
    setState(() => _scale = DisplayPrefs.instance.scale);
  }

  /// Geser satu langkah (dipakai tombol A- / A+).
  Future<void> step(int dir) async {
    const list = DisplayPrefs.scales;
    var i = list.indexWhere((s) => (s - _scale).abs() < 0.01);
    if (i < 0) {
      // nilai di luar daftar: pilih yang terdekat
      i = 0;
      for (var k = 0; k < list.length; k++) {
        if ((list[k] - _scale).abs() < (list[i] - _scale).abs()) i = k;
      }
    }
    final next = (i + dir).clamp(0, list.length - 1);
    await setScale(list[next]);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        textScaler: TextScaler.linear(
          (mq.textScaler.scale(1.0) * _scale).clamp(0.8, 1.8),
        ),
      ),
      child: widget.child,
    );
  }
}
