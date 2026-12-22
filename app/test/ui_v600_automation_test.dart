import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_automation_ui.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v6.0.0 automasi aplikasi Android', () {
    test('versi aplikasi 7.5.0 build 32', () {
      expect(AppVersion.name, '7.5.0');
      expect(AppVersion.build, 32);
    });

    test('kartu progres dari bubble app: langkah nyata, bukan karangan', () {
      final card = automationFromBubble(
        argsPreview: 'action=open, package=com.alightcreative.motion',
        output: 'membuka com.alightcreative.motion',
        pending: false,
        ok: true,
      );
      expect(card.title, contains('com.alightcreative.motion'));
      expect(card.steps.any((s) => s.label.contains('open')), isTrue);
      expect(card.steps.any((s) => s.label.contains('com.alightcreative.motion')), isTrue);
      expect(card.steps.last.ok, isTrue);
      expect(card.running, isFalse);
    });

    test('bubble gagal menampilkan Failed + alasan', () {
      final card = automationFromBubble(
        argsPreview: 'action=open, package=com.tidak.ada',
        output: 'ERROR: aplikasi tidak terpasang: com.tidak.ada',
        pending: false,
        ok: false,
      );
      expect(card.error, contains('tidak terpasang'));
      expect(card.steps.last.ok, isFalse);
    });

    test('bubble pending menampilkan Running', () {
      final card = automationFromBubble(
        argsPreview: 'action=share_files, paths=/a.jpg,/b.jpg,/c.jpg',
        output: '',
        pending: true,
        ok: true,
      );
      expect(card.running, isTrue);
      expect(card.steps.any((s) => s.running), isTrue);
      expect(card.steps.any((s) => s.label.contains('3 berkas')), isTrue);
    });

    testWidgets('kartu progres merender Completed dan Running', (t) async {
      await t.pumpWidget(_wrap(const AutomationProgressCard(
        title: 'Membuka Alight Motion',
        steps: [
          AutomationStep('Menyiapkan aksi: open'),
          AutomationStep('Target: com.alightcreative.motion'),
          AutomationStep('Menjalankan di HP', running: true),
        ],
        running: true,
      )));
      expect(find.byKey(const ValueKey('automation-card')), findsOneWidget);
      expect(find.text('Completed'), findsNWidgets(2));
      expect(find.text('Running'), findsOneWidget);
    });
  });
}
