import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/markdown_view.dart';
import 'package:myosa_app/theme.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

void main() {
  test('tema memakai keluarga font Inter di seluruh gaya utama', () {
    final t = Ag.theme();
    expect(t.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(t.textTheme.bodyLarge?.fontFamily, 'Inter');
    expect(t.textTheme.titleMedium?.fontFamily, 'Inter');
    expect(t.textTheme.bodySmall?.fontFamily, 'Inter');
  });

  test('stylesheet markdown memakai Inter, kode tetap monospace', () {
    final s = myosaMarkdownStyle();
    expect(s.p?.fontFamily, 'Inter', reason: 'paragraf jawaban harus Inter');
    expect(s.h1?.fontFamily, 'Inter');
    expect(s.h2?.fontFamily, 'Inter');
    expect(s.strong?.fontFamily, 'Inter');
    expect(s.listBullet?.fontFamily, 'Inter');
    expect(s.code?.fontFamily, Ag.mono);
  });

  testWidgets('MarkdownView tetap merender tanpa error dengan font Inter', (t) async {
    await t.pumpWidget(_wrap(const MarkdownView('# Judul\n\nParagraf isi jawaban.\n\n```dart\nvoid main() {}\n```\n')));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Judul'), findsWidgets);
    expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
  });
}
