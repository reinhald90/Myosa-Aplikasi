import 'dart:convert';

import 'package:flutter/services.dart';

/// Hasil satu eksekusi preset Termux:API.
class TermuxResult {
  const TermuxResult({
    required this.ok,
    required this.output,
    this.stderr = '',
    this.exit = -1,
    this.error,
  });

  final bool ok;
  final String output;
  final String stderr;
  final int exit;
  final String? error;

  static TermuxResult failure(String msg) =>
      TermuxResult(ok: false, output: '', error: msg);

  static TermuxResult fromMap(Map<String, dynamic> m) => TermuxResult(
        ok: m['ok'] == true,
        output: (m['result'] ?? '').toString(),
        stderr: (m['stderr'] ?? '').toString(),
        exit: (m['exit'] as num?)?.toInt() ?? -1,
        error: m['error']?.toString(),
      );

  /// Ringkasan untuk dikirim balik ke backend / ditampilkan di log.
  String get summary {
    if (!ok) return 'GAGAL: ${error ?? 'exit $exit'}';
    final body = output.trim();
    return body.isEmpty ? 'OK' : body;
  }
}

/// Jembatan Dart → TermuxBridge.kt (MethodChannel `myosa/device`).
class TermuxApi {
  TermuxApi._();
  static final TermuxApi instance = TermuxApi._();

  static const _ch = MethodChannel('myosa/device');

  bool installed = false;
  bool runPermission = false;
  Map<String, dynamic> presets = {};

  bool get ready => installed && runPermission;

  Future<void> refresh() async {
    try {
      final raw = await _ch.invokeMethod<String>('termuxStatus');
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      installed = map['termux_installed'] == true;
      runPermission = map['run_command_permission'] == true;
      presets = (map['presets'] as Map?)?.cast<String, dynamic>() ?? {};
    } catch (_) {
      installed = false;
      runPermission = false;
    }
  }

  /// Preset sensitif (kamera, lokasi, kontak, SMS, clipboard, TTS).
  bool isSensitive(String preset) =>
      (presets[preset] as Map?)?['sensitive'] == true;

  /// Izin Android yang dibutuhkan preset (kosong kalau tidak perlu).
  String androidPermission(String preset) =>
      ((presets[preset] as Map?)?['android_permission'] ?? '').toString();

  /// Minta izin runtime Android untuk preset. true = diizinkan.
  Future<bool> requestPermission(String preset) async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>(
          'requestAndroidPermission', {'preset': preset});
      return r?['granted'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openTermuxPermissionSettings() async {
    try {
      return await _ch.invokeMethod<bool>('termuxOpenPermission') == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openTermux() async {
    try {
      return await _ch.invokeMethod<bool>('termuxOpenApp') == true;
    } catch (_) {
      return false;
    }
  }

  /// Jalankan preset. [args] hanya boleh argumen tambahan sederhana.
  Future<TermuxResult> run(
    String preset, {
    List<String> args = const [],
    bool allowSensitive = false,
    int timeoutMs = 20000,
  }) async {
    if (!ready) {
      return TermuxResult.failure(installed
          ? 'Izin RUN_COMMAND Termux belum diberikan'
          : 'Termux belum terpasang');
    }
    if (isSensitive(preset) && !allowSensitive) {
      return TermuxResult.failure(
          'aksi sensitif "$preset" dimatikan. Aktifkan di tab HP.');
    }
    final perm = androidPermission(preset);
    if (perm.isNotEmpty) {
      final granted = await requestPermission(preset);
      if (!granted) {
        return TermuxResult.failure('izin Android $perm belum diberikan');
      }
    }
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('termuxRun', {
        'preset': preset,
        'args': args,
        'timeoutMs': timeoutMs,
        'allowSensitive': allowSensitive,
      });
      if (r == null) return TermuxResult.failure('tidak ada jawaban platform');
      return TermuxResult.fromMap(r);
    } catch (e) {
      return TermuxResult.failure('$e');
    }
  }
}
