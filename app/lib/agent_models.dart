import 'api.dart';

/// Pengaturan agent dari backend: mode kerja, tingkat izin, kedalaman berpikir.
class AgentSettings {
  String mode = 'dev';
  int perm = 1;
  String deep = 'normal';
  Map<String, String> modes = {};
  Map<String, Map<String, String>> permLevels = {};

  static final AgentSettings instance = AgentSettings._();
  AgentSettings._();

  bool get loaded => modes.isNotEmpty;

  String modeLabel(String m) => modes[m] ?? m;
  String permName() => permLevels['$perm']?['name'] ?? 'L$perm';
  String permDesc() => permLevels['$perm']?['desc'] ?? '';

  Future<void> load({String sessionId = 'default'}) async {
    final r = await Api.instance.get('/api/settings', {'session_id': sessionId});
    mode = (r['mode'] ?? 'dev').toString();
    perm = (r['perm'] as num?)?.toInt() ?? 1;
    deep = (r['deep'] ?? 'normal').toString();
    modes = (r['modes'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ?? {};
    final pl = (r['perm_levels'] as Map?) ?? {};
    permLevels = pl.map((k, v) => MapEntry(
          k.toString(),
          (v as Map).map((a, b) => MapEntry(a.toString(), b.toString())),
        ));
  }

  Future<void> save({String? mode, int? perm, String? deep, String sessionId = 'default'}) async {
    final body = <String, dynamic>{'session_id': sessionId};
    if (mode != null) body['mode'] = mode;
    if (perm != null) body['perm'] = perm;
    if (deep != null) body['deep'] = deep;
    final r = await Api.instance.put('/api/settings', body);
    this.mode = (r['mode'] ?? this.mode).toString();
    this.perm = (r['perm'] as num?)?.toInt() ?? this.perm;
    this.deep = (r['deep'] ?? this.deep).toString();
  }
}

/// Satu peran tim sub-agen.
class TeamRole {
  const TeamRole(this.id, this.label, this.brief);
  final String id;
  final String label;
  final String brief;

  static const all = [
    TeamRole('arsitek', 'Arsitek', 'rancang struktur & urutan kerja'),
    TeamRole('peneliti', 'Peneliti', 'cari konteks & fakta'),
    TeamRole('bangun1', 'Bangun 1', 'tulis file bagian A'),
    TeamRole('bangun2', 'Bangun 2', 'tulis file bagian B'),
    TeamRole('penguji', 'Penguji', 'cari bug & tulis uji'),
    TeamRole('keamanan', 'Keamanan', 'tinjau izin & validasi'),
  ];
}

/// Hasil jalankan tim.
class TeamResult {
  TeamResult({required this.tugas, required this.elapsed, required this.hasil});
  final String tugas;
  final double elapsed;
  final Map<String, String> hasil;

  static TeamResult fromJson(Map<String, dynamic> j) => TeamResult(
        tugas: (j['tugas'] ?? '').toString(),
        elapsed: (j['elapsed'] as num?)?.toDouble() ?? 0,
        hasil: (j['hasil'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ?? {},
      );
}

/// Satu baris hasil Doctor.
class DoctorCheck {
  const DoctorCheck(this.name, this.ok, this.detail, this.hint);
  final String name;
  final bool ok;
  final String detail;
  final String hint;

  static DoctorCheck fromJson(Map<String, dynamic> j) => DoctorCheck(
        (j['name'] ?? '').toString(),
        j['ok'] == true,
        (j['detail'] ?? '').toString(),
        (j['hint'] ?? '').toString(),
      );
}

class ServerUsage {
  const ServerUsage({
    required this.host,
    required this.os,
    required this.kernel,
    required this.uptime,
    required this.load,
    required this.cpu,
    required this.memUsed,
    required this.memTotal,
    required this.diskUsed,
    required this.diskTotal,
  });

  final String host, os, kernel, uptime, load;
  final int cpu, memUsed, memTotal;
  final String diskUsed, diskTotal;

  double get memPct => memTotal == 0 ? 0 : memUsed / memTotal;

  static ServerUsage fromJson(Map<String, dynamic> j) => ServerUsage(
        host: (j['host'] ?? '').toString(),
        os: (j['os'] ?? '').toString(),
        kernel: (j['kernel'] ?? '').toString(),
        uptime: (j['uptime'] ?? '').toString(),
        load: (j['load'] ?? '').toString(),
        cpu: (j['cpu'] as num?)?.toInt() ?? 0,
        memUsed: (j['mem_used'] as num?)?.toInt() ?? 0,
        memTotal: (j['mem_total'] as num?)?.toInt() ?? 0,
        diskUsed: (j['disk_used'] ?? '').toString(),
        diskTotal: (j['disk_total'] ?? '').toString(),
      );
}
