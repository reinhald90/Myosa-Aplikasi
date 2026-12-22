import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/myosa_android_bridge.dart';
import 'package:myosa_app/splash_screen.dart';
import 'package:myosa_app/theme.dart';
import 'package:myosa_app/voice_v400.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// v8.4.0: versi, SplashScreen baru, TTS (error jelas), Bagikan (via
/// channel myosa/device + fallback), dan bridge deviceCall.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget wrap(Widget c) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: c));

  test('versi 8.4.0 build 42', () {
    expect(AppVersion.name, '8.4.0');
    expect(AppVersion.build, 42);
  });

  testWidgets('SplashScreen menampilkan MYOSA, status, dan versi', (t) async {
    await t.pumpWidget(const MaterialApp(home: SplashScreen(status: 'Menyambung…')));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('MYOSA'), findsOneWidget);
    expect(find.text('Menyambung…'), findsOneWidget);
    expect(find.textContaining('v8.4.0 · build 42'), findsOneWidget);
  });

  test('deviceCall share: ok dari channel myosa/device', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('myosa/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'share') {
        return '{"ok":true,"result":"dialog bagikan dibuka","targets":5}';
      }
      return null;
    });
    final r = await MyosaAndroidBridge.instance.deviceCall('share', {'text': 'halo'});
    expect(r.ok, isTrue);
    expect(r.data['targets'], 5);
    messenger.setMockMethodCallHandler(ch, null);
  });

  test('deviceCall share: pesan galat jelas bila tidak ada aplikasi', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('myosa/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (call) async {
      return '{"ok":false,"error":"tidak ada aplikasi yang bisa menerima teks"}';
    });
    final r = await MyosaAndroidBridge.instance.deviceCall('share', {'text': 'halo'});
    expect(r.ok, isFalse);
    expect(r.error, contains('tidak ada aplikasi'));
    messenger.setMockMethodCallHandler(ch, null);
  });

  test('VoiceService.speakError: ok -> null, gagal -> pesan', () async {
    const ch = MethodChannel('myosa/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'speak') return '{"ok":true,"result":"TTS dimulai"}';
      return null;
    });
    expect(await VoiceService.instance.speakError('halo'), isNull);
    expect(await VoiceService.instance.speakError('   '), isNotNull);
    messenger.setMockMethodCallHandler(ch, (call) async {
      if (call.method == 'speak') {
        return '{"ok":false,"error":"mesin TTS tidak tersedia di perangkat ini"}';
      }
      return null;
    });
    expect(await VoiceService.instance.speakError('halo'),
        contains('mesin TTS tidak tersedia'));
    messenger.setMockMethodCallHandler(ch, null);
  });
}
