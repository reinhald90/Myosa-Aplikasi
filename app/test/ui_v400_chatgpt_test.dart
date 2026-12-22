import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/app_version.dart';
import 'package:myosa_app/artifacts_v400.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(
      theme: Ag.theme(),
      home: Scaffold(body: child),
    );

void main() {
  group('v4.0.0 5 fitur ala ChatGPT', () {
    test('versi 8.0.0 build 38', () {
      expect(AppVersion.name, '8.0.0');
      expect(AppVersion.build, 38);
    });

    test('Canvas: ekstrak artifact html, mermaid, dan kode', () {
      const text = 'contoh:\n```html\n<html><title>Halaman Uji</title></html>\n```\n'
          '```mermaid\ngraph TD\nA-->B\n```\n'
          '```python\ndef hitung(x):\n  return x\nprint(1)\nprint(2)\nprint(3)\n'
          'print(4)\nprint(5)\n```';
      final arts = extractArtifactsLocal(text);
      expect(arts.length, 3);
      expect(arts.map((a) => a.kind), containsAll(['html', 'mermaid', 'code']));
      expect(arts.first.title, 'Halaman Uji');
      expect(arts.first.previewable, isTrue);
      expect(arts.last.title, 'hitung.py');
    });

    test('Canvas: blok pendek tanpa bahasa tidak dijadikan artifact', () {
      const text = '```\nls\n```';
      expect(extractArtifactsLocal(text), isEmpty);
    });

    testWidgets('Canvas: kartu artifact menampilkan judul dan tombol Canvas',
        (t) async {
      final a = extractArtifactsLocal('```html\n<title>Halo</title>\n```').first;
      await t.pumpWidget(_wrap(ArtifactCard(artifact: a, onOpen: () {})));
      expect(find.text('Halo'), findsOneWidget);
      expect(find.text('Canvas'), findsOneWidget);
    });

    testWidgets('Canvas: layar menampilkan kode', (t) async {
      final a = extractArtifactsLocal('```python\nprint("hi")\nprint(2)\nprint(3)\n'
          'print(4)\nprint(5)\nprint(6)\nprint(7)\n```').first;
      await t.pumpWidget(MaterialApp(theme: Ag.theme(), home: CanvasScreen(artifact: a)));
      expect(find.byKey(const ValueKey('canvas-code')), findsOneWidget);
      expect(find.textContaining('print("hi")'), findsOneWidget);
    });
  });
}
