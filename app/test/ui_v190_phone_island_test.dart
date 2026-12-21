// Uji: phoneControl dari DeviceService membuat Dynamic Island aktif.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/chat_controller.dart';
import 'package:myosa_app/control_island.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) =>
    MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

void main() {
  group('Dynamic Island dari status perangkat', () {
    testWidgets('island aktif saat phoneControl true', (t) async {
      final c = ChatController();
      c.setPhoneControl(true, action: 'tap 540,1200');

      await t.pumpWidget(_wrap(ControlIsland(
        active: c.phoneControl,
        busy: true,
        action: c.phoneAction,
        history: c.phoneHistory,
        startedAt: DateTime.now(),
      )));
      await t.pump(const Duration(milliseconds: 60));

      expect(find.text('Myosa mengendalikan HP'), findsOneWidget);
      expect(find.textContaining('tap 540,1200'), findsWidgets);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('riwayat aksi perangkat tersimpan maks 4', (t) async {
      final c = ChatController();
      for (final a in ['tap 1,1', 'swipe', 'screenshot', 'input_text', 'tap 2,2']) {
        c.setPhoneControl(true, action: a);
      }
      expect(c.phoneHistory.length, 4);
      expect(c.phoneHistory.first, 'tap 2,2');
      expect(c.phoneHistory.contains('tap 1,1'), isFalse);

      c.setPhoneControl(false);
      expect(c.phoneAction, isEmpty);
    });

    testWidgets('setPhoneControl mengabari listener saat berubah', (t) async {
      final c = ChatController();
      var n = 0;
      c.addListener(() => n++);
      c.setPhoneControl(true, action: 'dump');
      c.setPhoneControl(true, action: 'dump'); // sama -> tidak notify
      expect(n, 1);
      c.setPhoneControl(false);
      expect(n, 2);
    });
  });
}
