import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/design_tokens.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('versi aplikasi v1.4.0', () {
    test('nomor versi sesuai rilis', () {
      expect(AppVersion.name, '1.6.0');
      expect(AppVersion.build, 10);
      expect(AppVersion.label, '1.6.0 (10)');
      expect(AppVersion.codename.isNotEmpty, isTrue);
    });
  });

  group('token desain', () {
    test('radius dan durasi konsisten', () {
      expect(Ds.rPill, greaterThan(Ds.rLg));
      expect(Ds.brMd.topLeft.x, Ds.rMd);
      expect(Ds.fast.inMilliseconds, lessThan(Ds.base.inMilliseconds));
      expect(Ds.base.inMilliseconds, lessThan(Ds.slow.inMilliseconds));
    });

    test('bayangan lembut tipis, bukan glow', () {
      final sh = Ds.softShadow();
      expect(sh, isNotEmpty);
      expect(sh.first.color.opacity, lessThan(.35));
      expect(Ag.glow(Ag.violet), isEmpty);
    });
  });

  group('komponen UI baru', () {
    testWidgets('StatusPill menampilkan label dan warna', (t) async {
      await t.pumpWidget(_wrap(const Center(
        child: StatusPill(label: 'online', color: Ag.sage, compact: true),
      )));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('online'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('SuggestionCard bisa disentuh dan memanggil aksi', (t) async {
      var tapped = 0;
      await t.pumpWidget(_wrap(Center(
        child: SizedBox(
          width: 320,
          child: SuggestionCard(
            icon: Icons.folder_open_rounded,
            title: 'Ringkas folder /root',
            subtitle: 'Lihat isi folder lalu ringkas 5 file terbaru',
            onTap: () => tapped++,
          ),
        ),
      )));
      await t.pump(const Duration(milliseconds: 30));
      expect(find.text('Ringkas folder /root'), findsOneWidget);

      await t.tap(find.byType(SuggestionCard));
      await t.pump(const Duration(milliseconds: 200));
      expect(tapped, 1);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('MyosaAvatar, FadeSlideIn, SoftDivider aman dirender', (t) async {
      await t.pumpWidget(_wrap(const Column(
        children: [
          MyosaAvatar(size: 44),
          FadeSlideIn(child: Text('halo')),
          SoftDivider(label: 'seksi'),
        ],
      )));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byType(MyosaAvatar), findsOneWidget);
      expect(find.text('halo'), findsOneWidget);
      expect(find.text('SEKSI'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('StatusPill tidak overflow di layar sempit', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      await t.pumpWidget(_wrap(const Center(
        child: SizedBox(
          width: 150,
          child: StatusPill(
            label: 'mengontrol layar HP perangkat',
            color: Ag.violet,
            compact: true,
          ),
        ),
      )));
      await t.pump(const Duration(milliseconds: 30));
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}
