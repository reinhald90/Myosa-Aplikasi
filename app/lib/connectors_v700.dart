import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'oauth_loopback.dart';
import 'theme.dart';

/// Konektor ala Claude: katalog server MCP siap pasang (Blender, Canva, …).
class ConnectorsScreen extends StatefulWidget {
  const ConnectorsScreen({super.key});

  @override
  State<ConnectorsScreen> createState() => _ConnectorsScreenState();
}

class _ConnectorsScreenState extends State<ConnectorsScreen> {
  bool _loading = true;
  String? _err;
  List<Map<String, dynamic>> _rows = [];
  bool _busy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _muat();
  }

  Future<void> _muat() async {
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final d = await Api.instance.get('/api/connectors');
      if (!mounted) return;
      setState(() {
        _rows = (d['connectors'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = '$e';
        _loading = false;
      });
    }
  }

  /// Pasang konektor. Untuk konektor OAuth (canva): setelah terpasang,
  /// langsung buka browser ke halaman izin provider — begitu disetujui,
  /// callback masuk ke backend dan status jadi "Terhubung".
  Future<void> _pasang(Map<String, dynamic> c) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = 'Memasang ${c['name']}…';
    });
    try {
      final r = await Api.instance
          .post('/api/connectors/install', {'id': c['id']});
      if (!mounted) return;
      setState(() {
        _status = r['ok'] == true
            ? '${c['name']} terpasang.'
            : 'Gagal: ${r['error'] ?? '-'}';
      });
      await _muat();
      final oauth = c['oauth'] == true;
      if (oauth && r['ok'] == true) {
        await _loginOauth(c);
      }
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Fallback: user tempel URL callback yang tertangkap browser
  /// (mis. http://127.0.0.1:40695/api/oauth/callback?code=...&state=...)
  /// lalu aplikasi meneruskan code+state ke backend.
  Future<void> _tempelCallback(Map<String, dynamic> c) async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        title: const Text('Tempel URL callback', style: TextStyle(fontSize: 15)),
        content: TextField(
          controller: ctl,
          maxLines: 4,
          decoration: const InputDecoration(
              hintText: 'http://127.0.0.1:…/callback?code=…&state=…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kirim')),
        ],
      ),
    );
    if (ok != true) return;
    final raw = ctl.text.trim();
    if (raw.isEmpty) return;
    try {
      final uri = Uri.tryParse(raw);
      final code = uri?.queryParameters['code'] ?? '';
      final state = uri?.queryParameters['state'] ?? '';
      if (code.isEmpty || state.isEmpty) {
        setState(() => _status = 'URL tidak berisi code & state.');
        return;
      }
      setState(() {
        _busy = true;
        _status = 'Menukar kode ${c['name']}…';
      });
      final done = await Api.instance.post('/api/oauth/complete', {
        'provider': c['id'],
        'code': code,
        'state': state,
      });
      if (!mounted) return;
      setState(() => _status = done['ok'] == true
          ? '${c['name']} terhubung.'
          : 'Gagal menukar token: ${done['error'] ?? done['detail'] ?? '-'}');
      await _muat();
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mulai OAuth lalu buka browser: "langsung pergi ke web dan konek".
  ///
  /// Canva hanya menerima redirect loopback, jadi aplikasi membuka listener
  /// 127.0.0.1:<port>/callback di HP sendiri, mengarahkan browser ke sana,
  /// lalu meneruskan code+state ke backend (/api/oauth/complete).
  Future<void> _loginOauth(Map<String, dynamic> c) async {
    try {
      final redirect = await OAuthLoopback.instance.start();
      setState(() => _status = 'Menyiapkan OAuth…');
      final r = await Api.instance.post('/api/oauth/start', {
        'provider': c['id'],
        'redirect_base': redirect.replaceAll('/callback', ''),
      });
      final url = (r['authorize_url'] ?? '').toString();
      if (url.isEmpty) {
        await OAuthLoopback.instance.stop();
        setState(() => _status = 'Gagal: authorize_url kosong');
        return;
      }
      final uri = Uri.tryParse(url);
      if (uri == null) {
        await OAuthLoopback.instance.stop();
        setState(() => _status = 'URL OAuth tidak valid');
        return;
      }
      // tunggu callback di latar belakang
      final waiter = OAuthLoopback.instance.waitForCode();
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!mounted) return;
      setState(() => _status = opened
          ? 'Browser dibuka. Setujui izin ${c['name']} di browser…'
          : 'Tidak bisa membuka browser. URL: $url');
      final cb = await waiter;
      await OAuthLoopback.instance.stop();
      if (cb == null) {
        if (mounted) setState(() => _status = 'OAuth dibatalkan / waktu habis.');
        return;
      }
      if (cb['error'] != null) {
        if (mounted) setState(() => _status = 'OAuth ditolak: ${cb['error']}');
        return;
      }
      final done = await Api.instance.post('/api/oauth/complete', {
        'provider': c['id'],
        'code': cb['code'],
        'state': cb['state'],
      });
      if (!mounted) return;
      setState(() => _status = done['ok'] == true
          ? '${c['name']} terhubung.'
          : 'Gagal menukar token: ${done['error'] ?? done['detail'] ?? '-'}');
      await _muat();
    } catch (e) {
      await OAuthLoopback.instance.stop();
      if (mounted) setState(() => _status = 'Gagal mulai OAuth: $e');
    }
  }

  Future<void> _lepas(Map<String, dynamic> c) async {
    try {
      await Api.instance.delete('/api/connectors/${c['id']}');
      await _muat();
    } catch (e) {
      if (mounted) setState(() => _status = 'Gagal lepas: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(children: [
            const Icon(Icons.hub_outlined, size: 16, color: Ag.violet),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('Konektor',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            TextButton.icon(
              onPressed: _muat,
              icon: const Icon(Icons.refresh_rounded, size: 15),
              label: const Text('Muat', style: TextStyle(fontSize: 11.5)),
              style: TextButton.styleFrom(foregroundColor: Ag.violet),
            ),
          ]),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 1.5, color: Ag.violet),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Gagal memuat: $_err',
                style: const TextStyle(fontSize: 12, color: Ag.danger)),
          ),
        if (_status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Text(_status,
                key: const ValueKey('connector-status'),
                style: const TextStyle(fontSize: 11, color: Ag.dim)),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
            children: _rows
                .map((c) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Panel(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Ag.violet.withOpacity(.14),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: Ag.violet.withOpacity(.4)),
                                ),
                                child: const Icon(Icons.extension_outlined,
                                    size: 16, color: Ag.violet),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${c['name']}',
                                        style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: Ag.text)),
                                    Text('${c['transport']} · ${(c['tags'] ?? []).join(', ')}',
                                        style: const TextStyle(
                                            fontSize: 10,
                                            fontFamily: Ag.mono,
                                            color: Ag.dimmer)),
                                  ],
                                ),
                              ),
                              if (c['installed'] == true)
                                TextButton(
                                  onPressed: _busy ? null : () => _lepas(c),
                                  child: const Text('Lepas',
                                      style: TextStyle(
                                          fontSize: 11.5, color: Ag.danger)),
                                )
                              else
                                FilledButton(
                                  key: ValueKey('install-${c['id']}'),
                                  onPressed: _busy ? null : () => _pasang(c),
                                  style: FilledButton.styleFrom(
                                      backgroundColor: Ag.violet,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 6)),
                                  child: const Text('Pasang',
                                      style: TextStyle(fontSize: 11.5)),
                                ),
                            ]),
                            const SizedBox(height: 8),
                            Text('${c['desc']}',
                                style: const TextStyle(
                                    fontSize: 11.5, color: Ag.dim, height: 1.4)),
                            if ((c['requires'] ?? '').toString().isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Ag.clay.withOpacity(.12),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                      color: Ag.clay.withOpacity(.4)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.info_outline,
                                        size: 13, color: Ag.clay),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text('${c['requires']}',
                                          style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Ag.dim,
                                              height: 1.4)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (c['installed'] == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Row(children: [
                                  Text(c['oauth'] == true && c['oauth_connected'] != true
                                          ? 'TERPASANG · BELUM TERHUBUNG'
                                          : 'TERPASANG',
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: c['oauth'] == true && c['oauth_connected'] != true
                                              ? Ag.clay
                                              : Ag.sage)),
                                  const Spacer(),
                                  if (c['oauth'] == true)
                                    TextButton(
                                      key: ValueKey('oauth-paste-${c['id']}'),
                                      onPressed: _busy
                                          ? null
                                          : () => _tempelCallback(c),
                                      child: const Text('Tempel URL',
                                          style: TextStyle(
                                              fontSize: 11.5, color: Ag.dim)),
                                    ),
                                  if (c['oauth'] == true)
                                    TextButton(
                                      key: ValueKey('oauth-login-${c['id']}'),
                                      onPressed: _busy ? null : () => _loginOauth(c),
                                      child: const Text('Login',
                                          style: TextStyle(
                                              fontSize: 11.5, color: Ag.violet)),
                                    ),
                                ]),
                              ),
                          ],
                        ),
                      ),
                    ))
                .toList(),
          ),
        ),
      ],
    );
  }
}
