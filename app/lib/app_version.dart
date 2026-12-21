/// Versi aplikasi Myosa (klien Flutter).
///
/// Satu sumber kebenaran untuk nomor versi yang ditampilkan di UI.
/// Nilai ini harus selalu sama dengan `version:` di pubspec.yaml.
class AppVersion {
  const AppVersion._();

  /// Versi semantik tanpa build number.
  static const String name = '1.6.0';

  /// Build number (naik tiap rilis APK).
  static const int build = 10;

  /// Label lengkap untuk ditampilkan, mis. "1.6.0 (10)".
  static String get label => '$name ($build)';

  /// Nama rilis yang dibaca manusia.
  static const String codename = 'Command Cards, Control Island & Five Features';
}
