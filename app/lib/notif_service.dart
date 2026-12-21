import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notifikasi lokal Myosa: tanda bahwa tugas selesai / Myosa mengendalikan HP.
///
/// Aman dipakai di platform tanpa dukungan (web/test): semua panggilan
/// dibungkus try-catch sehingga UI tidak pernah gagal karena notifikasi.
class NotifService {
  NotifService._();
  static final instance = NotifService._();

  static const _kEnabled = 'flutter.myosa.notif.enabled';
  static const _channelId = 'myosa_control';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _enabled = true;

  bool get enabled => _enabled;

  /// Siapkan kanal notifikasi. Panggil sekali di main().
  Future<void> init() async {
    if (_ready || kIsWeb) return;
    try {
      final p = await SharedPreferences.getInstance();
      _enabled = p.getBool(_kEnabled) ?? true;

      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const ios = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        const InitializationSettings(android: android, iOS: ios),
      );

      // Kanal "Myosa" untuk status kendali HP.
      const ch = AndroidNotificationChannel(
        _channelId,
        'Kendali HP Myosa',
        description: 'Status saat Myosa mengendalikan perangkat',
        importance: Importance.low,
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(ch);
      _ready = true;
    } catch (_) {
      // platform tidak mendukung / plugin belum siap: abaikan
    }
  }

  Future<void> setEnabled(bool v) async {
    _enabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kEnabled, v);
    if (!v) await cancelControl();
  }

  /// Minta izin notifikasi (Android 13+).
  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    try {
      final impl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final ok = await impl?.requestNotificationsPermission();
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _show(int id, String title, String body,
      {bool ongoing = false}) async {
    if (!_ready || !_enabled || kIsWeb) return;
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Kendali HP Myosa',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: ongoing,
            autoCancel: !ongoing,
            showWhen: false,
          ),
        ),
      );
    } catch (_) {
      // abaikan
    }
  }

  /// Tampilkan / perbarui notifikasi "sedang mengendalikan HP".
  Future<void> controlActive(String action) async {
    await _show(
      1001,
      'Myosa mengendalikan HP',
      action.isEmpty ? 'kendali aktif' : action,
      ongoing: true,
    );
  }

  /// Hapus notifikasi kendali saat selesai.
  Future<void> cancelControl() async {
    if (!_ready || kIsWeb) return;
    try {
      await _plugin.cancel(1001);
    } catch (_) {}
  }

  /// Beri tahu saat jawaban agent selesai.
  Future<void> turnDone({int steps = 0, double elapsed = 0}) async {
    final s = steps > 0 ? ' · $steps langkah' : '';
    final t = elapsed > 0 ? ' · ${elapsed.toStringAsFixed(0)}s' : '';
    await _show(1002, 'Myosa selesai', 'Jawaban siap$s$t');
  }

  /// Beri tahu saat ada permintaan izin.
  Future<void> approvalNeeded(String tool) async {
    await _show(1003, 'Butuh izin', tool.isEmpty ? 'Aksi menunggu persetujuan' : tool);
  }
}

/// Cek apakah platform mendukung notifikasi lokal.
bool notifSupported() => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
