/// Versi aplikasi Myosa (klien Flutter).
///
/// Satu sumber kebenaran untuk nomor versi yang ditampilkan di UI.
/// Nilai ini harus selalu sama dengan `version:` di pubspec.yaml.
class AppVersion {
  const AppVersion._();

  /// Versi semantik tanpa build number.
  static const String name = '1.4.0';

  /// Build number (naik tiap rilis APK).
  static const int build = 8;

  /// Label lengkap untuk ditampilkan, mis. "1.4.0 (8)".
  static String get label => '$name ($build)';

  /// Nama rilis yang dibaca manusia.
  static const String codename = 'Polish & Clarity';
}
