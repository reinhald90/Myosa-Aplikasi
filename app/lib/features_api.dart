import 'api.dart';
import 'agent_models.dart';
import 'history_models.dart';

/// Klien fitur Myosa: doctor, shield, catatan, ekspor, tim 6 agen.
class FeaturesApi {
  FeaturesApi._();
  static final FeaturesApi instance = FeaturesApi._();

  Future<Map<String, dynamic>> doctor() => Api.instance.get('/api/doctor');

  Future<Map<String, dynamic>> shield() => Api.instance.get('/api/shield');

  Future<List<String>> notes({int limit = 10}) async {
    final r = await Api.instance.get('/api/notes', {'limit': '$limit'});
    return (r['notes'] as List? ?? [])
        .map((e) => ((e as Map)['line'] ?? '').toString())
        .toList();
  }

  Future<bool> addNote(String text) async {
    final r = await Api.instance.post('/api/notes', {'text': text});
    return r['ok'] == true;
  }

  Future<String> exportChat(String sessionId) async {
    final r = await Api.instance.post('/api/chat/export', {'session_id': sessionId});
    return (r['path'] ?? '').toString();
  }

  Future<TeamResult> runTeam(String tugas, {String sessionId = 'default'}) async {
    final r = await Api.instance.post('/api/team', {
      'tugas': tugas,
      'session_id': sessionId,
    });
    return TeamResult.fromJson(r);
  }

  Future<ServerUsage?> usage() async {
    try {
      return ServerUsage.fromJson(await Api.instance.get('/api/usage'));
    } catch (_) {
      return null;
    }
  }

  Future<List<ChatSummary>> chats({String query = ''}) =>
      HistoryApi.instance.list(query: query);
}
