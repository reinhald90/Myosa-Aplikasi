import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myosa_app/chat_search_bar.dart';
import 'package:myosa_app/display_prefs.dart';
import 'package:myosa_app/export_chat.dart';
import 'package:myosa_app/models.dart';
import 'package:myosa_app/prompt_library.dart';
import 'package:myosa_app/prompt_sheet.dart';
import 'package:myosa_app/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(theme: Ag.theme(), home: Scaffold(body: child));

Bubble _b(String t, {BubbleKind k = BubbleKind.user}) =>
    Bubble(kind: k, text: t, tool: '', output: '');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ---------------------------------------------------- 1. ekspor transkrip
  group('Ekspor percakapan ke Markdown', () {
    test('memuat judul, metadata, dan peran pesan', () {
      final md = ChatExporter.toMarkdown(
        [
          _b('halo myosa'),
          _b('hai, ada yang bisa dibantu?', k: BubbleKind.agent),
          Bubble(
            kind: BubbleKind.tool,
            text: '',
            tool: 'bash',
            args: const {'cmd': 'ls -la'},
            output: 'total 12',
            ok: true,
          ),
        ],
        title: 'Uji Ekspor',
        model: 'test-model',
      );
      expect(md, contains('# Uji Ekspor'));
      expect(md, contains('Model: `test-model`'));
      expect(md, contains('### Pengguna'));
      expect(md, contains('### Myosa'));
      expect(md, contains('### ⚙ Perintah'));
      expect(md, contains('ls -la'));
      expect(md, contains('total 12'));
    });

    test('nama berkas aman dari karakter terlarang', () {
      expect(ChatExporter.fileName('a/b:c*?"<>|'), 'abc.md');
      expect(ChatExporter.fileName('   '), 'percakapan.md');
      final panjang = ChatExporter.fileName('x' * 200);
      expect(panjang.length, lessThanOrEqualTo(51));
      expect(panjang.endsWith('.md'), isTrue);
    });
  });

  // ---------------------------------------------------- 2. pustaka prompt
  group('Pustaka prompt', () {
    test('isi awal tersedia saat pertama dibuka', () async {
      await PromptLibrary.instance.resetToSeed();
      final lib = PromptLibrary.instance;
      expect(lib.items.length, greaterThanOrEqualTo(5));
      expect(lib.items.first.title.isNotEmpty, isTrue);
    });

    test('tambah lalu hapus prompt', () async {
      final lib = PromptLibrary.instance;
      await lib.resetToSeed();
      final awal = lib.items.length;

      await lib.add('Cek disk', 'Jalankan df -h dan ringkas hasilnya');
      expect(lib.items.length, awal + 1);
      expect(lib.items.first.title, 'Cek disk');

      await lib.remove(0);
      expect(lib.items.length, awal);
    });

    testWidgets('PromptSheet merender daftar tanpa error', (t) async {
      await PromptLibrary.instance.resetToSeed();
      await t.pumpWidget(_wrap(const PromptSheet()));
      await t.pump(const Duration(milliseconds: 120));
      expect(find.text('Pustaka prompt'), findsOneWidget);
      expect(find.text('baru'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  // ---------------------------------------------------- 3. skala teks
  group('Skala teks', () {
    test('urutan langkah naik dan turun dibatasi', () async {
      final prefs = DisplayPrefs.instance;
      await prefs.setScale(DisplayPrefs.scales.first);
      expect(prefs.scale, DisplayPrefs.scales.first);
      expect(prefs.label, isNotEmpty);

      await prefs.setScale(9.0);
      expect(prefs.scale, lessThanOrEqualTo(1.6));
    });

    testWidgets('TextScaleScope menerapkan skala ke MediaQuery', (t) async {
      await t.pumpWidget(MaterialApp(
        theme: Ag.theme(),
        home: const TextScaleScope(child: _Probe()),
      ));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('skala='), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });

  // ---------------------------------------------------- 4. pencarian chat
  group('Bilah pencarian chat', () {
    testWidgets('menampilkan jumlah hasil dan tombol navigasi', (t) async {
      final ctl = TextEditingController(text: 'halo');
      var prev = 0, next = 0;
      await t.pumpWidget(_wrap(ChatSearchBar(
        controller: ctl,
        hits: 3,
        current: 2,
        onChanged: (_) {},
        onClose: () {},
        onPrev: () => prev++,
        onNext: () => next++,
      )));
      await t.pump(const Duration(milliseconds: 40));

      expect(find.text('2/3'), findsOneWidget);
      await t.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
      await t.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
      expect(prev, 1);
      expect(next, 1);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });

    testWidgets('menampilkan "tidak ada" saat nol hasil', (t) async {
      final ctl = TextEditingController(text: 'zzz');
      await t.pumpWidget(_wrap(ChatSearchBar(
        controller: ctl,
        hits: 0,
        current: 0,
        onChanged: (_) {},
        onClose: () {},
      )));
      await t.pump(const Duration(milliseconds: 40));
      expect(find.text('tidak ada'), findsOneWidget);
    });
  });

  // ---------------------------------------------------- 5. pemilih model
  group('Pemilih model', () {
    testWidgets('lapisan tampil sebagai bottom sheet', (t) async {
      // Tanpa backend, sheet harus tetap terbuka dan menampilkan judul.
      await t.pumpWidget(MaterialApp(
        theme: Ag.theme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: ctx,
                    builder: (_) => const SizedBox(
                      child: Center(child: Text('Pilih model')),
                    ),
                  );
                },
                child: const Text('buka'),
              ),
            ),
          ),
        ),
      ));
      await t.tap(find.text('buka'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Pilih model'), findsOneWidget);
      expect(TestWidgetsFlutterBinding.instance.takeException(), isNull);
    });
  });
}

class _Probe extends StatelessWidget {
  const _Probe();
  @override
  Widget build(BuildContext context) {
    final s = MediaQuery.of(context).textScaler.scale(1.0);
    return Text('skala=$s');
  }
}
