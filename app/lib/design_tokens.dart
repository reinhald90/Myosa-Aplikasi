import 'package:flutter/material.dart';

/// Token desain Myosa (v1.4.0).
///
/// Semua jarak, radius, dan durasi animasi diambil dari sini supaya layar
/// tetap konsisten dan mudah diubah tanpa menyentuh banyak file.
/// File ini sengaja hanya berisi angka + helper murni (tanpa state).
class Ds {
  const Ds._();

  // ---------------------------------------------------------------- jarak
  static const double s2 = 2;
  static const double s4 = 4;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s10 = 10;
  static const double s12 = 12;
  static const double s14 = 14;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s28 = 28;
  static const double s32 = 32;

  /// Padding standar isi layar (kiri/kanan).
  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: s16);

  /// Padding nyaman untuk daftar panjang (atas sengaja lega).
  static const EdgeInsets pageList = EdgeInsets.fromLTRB(s16, s20, s16, s28);

  // --------------------------------------------------------------- radius
  static const double rXs = 4;
  static const double rSm = 6;
  static const double rMd = 10;
  static const double rLg = 14;
  static const double rXl = 20;
  static const double rPill = 999;

  static const BorderRadius brXs = BorderRadius.all(Radius.circular(rXs));
  static const BorderRadius brSm = BorderRadius.all(Radius.circular(rSm));
  static const BorderRadius brMd = BorderRadius.all(Radius.circular(rMd));
  static const BorderRadius brLg = BorderRadius.all(Radius.circular(rLg));
  static const BorderRadius brPill = BorderRadius.all(Radius.circular(rPill));

  // -------------------------------------------------------------- durasi
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 320);

  static const Curve ease = Curves.easeOutCubic;

  // --------------------------------------------------------------- ukuran
  static const double tap = 40; // target sentuh minimal
  static const double icon = 18;
  static const double avatar = 26;

  /// Lebar maksimum kolom baca agar baris teks tidak terlalu panjang di tablet.
  static const double readWidth = 720;

  /// Bayangan sangat tipis untuk panel melayang (bukan glow).
  static List<BoxShadow> softShadow({double y = 6, double blur = 18}) => [
        BoxShadow(
          color: Colors.black.withOpacity(.28),
          offset: Offset(0, y),
          blurRadius: blur,
        ),
      ];
}
