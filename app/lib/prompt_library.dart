import 'package:shared_preferences/shared_preferences.dart';

/// Satu perintah siap pakai di pustaka prompt.
class PromptItem {
  PromptItem({required this.title, required this.body});
  final String title;
  final String body;

  Map<String, dynamic> toJson() => {'t': title, 'b': body};

  static PromptItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = (raw['t'] ?? '').toString();
    final b = (raw['b'] ?? '').toString();
    if (b.trim().isEmpty) return null;
    return PromptItem(title: t.isEmpty ? 'Tanpa judul' : t, body: b);
  }
}

/// Pustaka prompt lokal: disimpan di SharedPreferences (tanpa server).
///
/// Isi awal sengaja berupa perintah yang memang sering dipakai di Myosa
/// (cek server, audit, ringkas berkas) supaya langsung berguna.
class PromptLibrary {
  PromptLibrary._();
  static final instance = PromptLibrary._();

  static const _key = 'flutter.myosa.prompts';

  static final List<PromptItem> _seed = [
    PromptItem(
      title: 'Cek kesehatan server',
      body: 'Cek kesehatan server: disk, memori, beban CPU, dan layanan yang gagal. '
          'Ringkas dalam tabel dan sebutkan yang perlu tindakan.',
    ),
    PromptItem(
      title: 'Ringkas folder',
      body: 'Lihat isi folder /root, lalu ringkas 5 berkas yang paling baru diubah '
          'beserta satu kalimat isi tiap berkas.',
    ),
    PromptItem(
      title: 'Audit keamanan ringan',
      body: 'Audit defensif singkat: port yang terbuka, status firewall, percobaan login gagal, '
          'dan layanan dengan versi usang. Jangan mengeksploitasi apa pun.',
    ),
    PromptItem(
      title: 'Cari teks di berkas',
      body: 'Cari berkas yang mengandung kata "myosa" di /root, tampilkan 10 hasil pertama '
          'beserta nomor barisnya.',
    ),
    PromptItem(
      title: 'Rapikan proyek',
      body: 'Periksa proyek di folder ini: jalankan pengecekan sintaks/lint, lalu laporkan '
          'masalah yang ditemukan tanpa mengubah apa pun sampai saya setujui.',
    ),
  ];

  List<PromptItem> _items = [];
  bool _loaded = false;

  List<PromptItem> get items => List.unmodifiable(_items);

  Future<void> load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList(_key) ?? const [];
    final out = <PromptItem>[];
    for (final line in raw) {
      // format simpan: "judul\u0001isi"
      final i = line.indexOf('\u0001');
      if (i <= 0) continue;
      final it = PromptItem(title: line.substring(0, i), body: line.substring(i + 1));
      if (it.body.trim().isNotEmpty) out.add(it);
    }
    _items = out.isEmpty ? List.of(_seed) : out;
    _loaded = true;
    if (out.isEmpty) await _persist();
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(
      _key,
      _items.map((e) => '${e.title}\u0001${e.body}').toList(),
    );
  }

  Future<void> add(String title, String body) async {
    await load();
    _items.insert(0, PromptItem(
      title: title.trim().isEmpty ? 'Tanpa judul' : title.trim(),
      body: body.trim(),
    ));
    await _persist();
  }

  Future<void> remove(int index) async {
    await load();
    if (index < 0 || index >= _items.length) return;
    _items.removeAt(index);
    await _persist();
  }

  Future<void> resetToSeed() async {
    _items = List.of(_seed);
    _loaded = true;
    await _persist();
  }
}
