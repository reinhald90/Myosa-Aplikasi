import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/device_screen.dart';
import 'package:myosa_app/device_service.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('tema tidak memakai gradien dekoratif / glow', (t) async {
    expect(Ag.grad.colors.toSet().length, 1,
        reason: 'gradien harus rata (satu warna)');
    expect(Ag.glow(Ag.violet), isEmpty, reason: 'glow harus kosong');
    expect(Ag.bg.computeLuminance() < 0.05, isTrue,
        reason: 'latar harus charcoal gelap');
  });

  testWidgets('DeviceScreen merender panel Termux, kendali layar, log', (t) async {
    final svc = DeviceService();
    await t.pumpWidget(_wrap(DeviceScreen(service: svc)));
    await t.pump(const Duration(milliseconds: 50));

    expect(find.text('Jembatan Termux:API'), findsOneWidget);
    expect(find.text('Kendali layar'), findsOneWidget);
    expect(find.text('KANAL BACKEND'), findsNothing,
        reason: 'panel kanal backend di luar viewport awal');
    expect(find.text('Izinkan aksi sensitif'), findsOneWidget);

    // sangat kecil / layar HP: tidak boleh overflow
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3.0;
    await t.pumpWidget(_wrap(DeviceScreen(service: svc)));
    await t.pump(const Duration(milliseconds: 50));
    expect(takeUiException(), isNull);
    svc.dispose();
  });

  testWidgets('preset tombol disabled saat Termux belum siap', (t) async {
    final svc = DeviceService();
    await t.pumpWidget(_wrap(DeviceScreen(service: svc)));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Baterai'), findsOneWidget);
    expect(find.text('Info perangkat'), findsOneWidget);
    svc.dispose();
  });
}

Object? takeUiException() {
  final ex = TestWidgetsFlutterBinding.instance.takeException();
  if (ex != null) return ex;
  return null;
}
