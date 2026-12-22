import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:myosa_app/app_version.dart";
import "package:myosa_app/command_bullet_v810.dart";
import "package:myosa_app/theme.dart";

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group("v8.1.0 penanda tool pakai logo Myosa", () {
    test("versi 8.4.0 build 42", () {
      expect(AppVersion.name, "8.4.0");
      expect(AppVersion.build, 42);
    });

    testWidgets("bullet memakai logo, bukan emoji", (t) async {
      await t.pumpWidget(_wrap(const MyosaToolBullet(pending: false, tone: Ag.sage)));
      expect(find.byKey(const ValueKey("myosa-tool-bullet")), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text("⏺"), findsNothing);
    });

    testWidgets("gutter keluaran menampilkan garis vertikal + isi", (t) async {
      await t.pumpWidget(_wrap(const MyosaOutputGutter(
        child: Text("total 12"),
      )));
      expect(find.text("total 12"), findsOneWidget);
      expect(find.text("⎿"), findsNothing);
    });
  });
}
