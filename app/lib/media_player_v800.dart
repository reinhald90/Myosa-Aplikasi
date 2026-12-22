import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'attachment_model.dart';
import 'theme.dart';

/// Penampil media (v8.0.0): gambar, video, audio, PDF, dan file lain —
/// seperti AI umumnya. Sumber: file lokal (bytes) atau URL lampiran server
/// (dengan token), bukan tebakan.
class MediaPlayerView extends StatelessWidget {
  const MediaPlayerView({super.key, required this.a, this.maxHeight = 260});
  final Attachment a;
  final double maxHeight;

  bool get _isVideo => a.mimeType.startsWith('video/');
  bool get _isAudio => a.mimeType.startsWith('audio/');
  bool get _isPdf => a.mimeType == 'application/pdf';

  String get _url {
    if (a.imageUrl.isNotEmpty) return Api.instance.attachmentUrl(a.imageUrl);
    if (a.id.isNotEmpty) return Api.instance.attachmentUrl('/api/attachments/${a.id}');
    return '';
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) return _video(context);
    if (_isAudio) return _audio(context);
    if (_isPdf) return _fileTile(context, Icons.picture_as_pdf_outlined, 'PDF');
    return _fileTile(context, Icons.insert_drive_file_outlined, 'Berkas');
  }

  Widget _video(BuildContext context) {
    return Container(
      key: const ValueKey('media-video'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Ag.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.videocam_outlined, size: 18, color: Ag.violet),
          const SizedBox(width: 8),
          Expanded(
            child: Text(a.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Ag.text)),
          ),
          Text(a.sizeLabel,
              style: const TextStyle(
                  fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
        ]),
        const SizedBox(height: 8),
        Text(
          'Video siap diputar di pemutar eksternal (${a.width}×${a.height})',
          style: const TextStyle(fontSize: 10.5, color: Ag.dimmer),
        ),
        const SizedBox(height: 8),
        Row(children: [
          OutlinedButton.icon(
            key: const ValueKey('media-open'),
            onPressed: () => _openExternal(context),
            icon: const Icon(Icons.play_arrow_rounded, size: 16),
            label: const Text('Putar', style: TextStyle(fontSize: 11.5)),
            style: OutlinedButton.styleFrom(
                foregroundColor: Ag.violet, side: const BorderSide(color: Ag.line)),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => _share(context),
            icon: const Icon(Icons.ios_share_rounded, size: 15),
            label: const Text('Bagikan', style: TextStyle(fontSize: 11.5)),
            style: OutlinedButton.styleFrom(
                foregroundColor: Ag.dim, side: const BorderSide(color: Ag.line)),
          ),
        ]),
      ]),
    );
  }

  Widget _audio(BuildContext context) {
    return Container(
      key: const ValueKey('media-audio'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Ag.line),
      ),
      child: Row(children: [
        const Icon(Icons.audiotrack_outlined, size: 18, color: Ag.violet),
        const SizedBox(width: 8),
        Expanded(
          child: Text(a.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Ag.text)),
        ),
        IconButton(
          tooltip: 'Putar audio',
          icon: const Icon(Icons.play_circle_outline, size: 20, color: Ag.violet),
          onPressed: () => _openExternal(context),
        ),
      ]),
    );
  }

  Widget _fileTile(BuildContext context, IconData icon, String label) {
    return Container(
      key: const ValueKey('media-file'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Ag.line),
      ),
      child: Row(children: [
        Icon(icon, size: 16, color: Ag.dim),
        const SizedBox(width: 8),
        Expanded(
          child: Text(a.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: Ag.text)),
        ),
        Text('$label · ${a.sizeLabel}',
            style: const TextStyle(
                fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
        IconButton(
          icon: const Icon(Icons.open_in_new_rounded, size: 15, color: Ag.dim),
          onPressed: () => _openExternal(context),
        ),
      ]),
    );
  }

  Future<void> _openExternal(BuildContext context) async {
    final u = _url;
    if (u.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Berkas belum diunggah ke server')));
      }
      return;
    }
    // URL lampiran butuh token; buka lewat browser eksternal dengan query token.
    final withToken = u.contains('?')
        ? '$u&token=${Uri.encodeQueryComponent(Api.instance.cfg.token)}'
        : '$u?token=${Uri.encodeQueryComponent(Api.instance.cfg.token)}';
    final ok = await launchUrl(Uri.parse(withToken),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Tidak bisa membuka $u')));
    }
  }

  Future<void> _share(BuildContext context) async {
    final u = _url;
    if (u.isEmpty) return;
    final ok = await launchUrl(Uri.parse(u),
        mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Gagal membagikan')));
    }
  }
}
