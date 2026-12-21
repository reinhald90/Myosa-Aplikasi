import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/chat_controller.dart';

void main() {
  group('v3.3.0 Dynamic Island tidak menggantung setelah kendali selesai', () {
    test('versi 5.0.0 build 24', () {
      expect(AppVersion.name, '5.0.0');
      expect(AppVersion.build, 24);
    });

    test('clearPhoneControl mematikan island seketika', () {
      final c = ChatController();
      c.setPhoneControl(true, action: 'tap 10,10');
      expect(c.phoneControl, isTrue);
      c.clearPhoneControl();
      expect(c.phoneControl, isFalse);
      expect(c.phoneAction, isEmpty);
      expect(c.phoneHistory, isEmpty);
      expect(c.phoneControlSeenAt, isNull);
    });

    test('masa tenggang island pendek (5 detik), lalu mati', () {
      final c = ChatController();
      c.setPhoneControl(true, action: 'tap 5,5');
      expect(c.phoneRecentlyControlled(const Duration(seconds: 5)), isTrue);
      c.setPhoneControl(false);
      // baru saja berakhir -> masih dalam masa tenggang
      expect(c.phoneRecentlyControlled(const Duration(seconds: 5)), isTrue);
      // setelah lewat 6 detik -> tidak lagi
      c.phoneControlSeenAt = DateTime.now().subtract(const Duration(seconds: 6));
      expect(c.phoneRecentlyControlled(const Duration(seconds: 5)), isFalse);
    });

    test('setPhoneControl(false) membersihkan aksi', () {
      final c = ChatController();
      c.setPhoneControl(true, action: 'swipe');
      c.setPhoneControl(false);
      expect(c.phoneAction, isEmpty);
    });
  });
}
