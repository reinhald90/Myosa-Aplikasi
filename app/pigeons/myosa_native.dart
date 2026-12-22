// Pigeon definisi API jembatan native Myosa (v7.3.0).
//
// Ini sumber kebenaran untuk Dart <-> Kotlin. Setelah diubah, jalankan:
//   dart run pigeon --input pigeons/myosa_native.dart
//
// Hasil:
//   lib/pigeon/native_api.g.dart
//   android/app/src/main/kotlin/com/myosa/myosa_app/pigeon/NativeApi.g.kt
//
// Semua method mengembalikan String JSON (sama seperti kontrak MethodChannel
// lama) supaya bisa langsung dipakai oleh MyosaAndroidBridge yang ada.

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(PigeonOptions(
  dartOut: 'lib/pigeon/native_api.g.dart',
  dartPackageName: 'myosa_app',
  kotlinOut:
      'android/app/src/main/kotlin/com/myosa/myosa_app/pigeon/NativeApi.g.kt',
  kotlinOptions: KotlinOptions(package: 'com.myosa.myosa_app.pigeon'),
))

/// Satu operasi native: nama op + argumen JSON.
class NativeCall {
  NativeCall({required this.op, required this.argsJson});
  String op;
  String argsJson;
}

/// Respons native: JSON string ({"ok":true,...} atau {"ok":false,"error":...}).
class NativeReply {
  NativeReply({required this.json});
  String json;
}

@HostApi()
abstract class NativeApi {
  /// Jalankan satu operasi native (info, battery, sensors, bridge_health, app_*).
  NativeReply call(NativeCall call);

  /// Status fitur native (izin/ketersediaan) sebagai JSON.
  String featureStatus();

  /// Kesehatan jembatan native (channel, versi, activity_ready).
  String bridgeHealth();

  /// Uji C++ (libmyosa_native): hitung + versi, membuktikan jalur NDK.
  String cppEcho(String text);
}
