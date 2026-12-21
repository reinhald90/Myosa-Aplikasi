import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'theme.dart';

/// Voice / Read Aloud (ala ChatGPT): kirim suara ke Android lewat channel
/// `myosa/device` (aksi native: tts, speech_recognize). Bila kanal belum ada
/// (platform lain), tombol memberi tahu dengan jujur.
class VoiceService {
  VoiceService._();
  static final VoiceService instance = VoiceService._();
  static const _ch = MethodChannel('myosa/device');

  bool _autoSpeak = false;
  double _rate = 1.0;

  bool get autoSpeak => _autoSpeak;
  double get rate => _rate;

  Future<void> load() async {
    try {
      final d = await Api.instance.get('/api/voice');
      _autoSpeak = d['auto_speak'] == true;
      _rate = ((d['rate'] ?? 1.0) as num).toDouble();
    } catch (_) {}
  }

  Future<void> setAutoSpeak(bool v) async {
    _autoSpeak = v;
    try {
      await Api.instance.put('/api/voice', {'auto_speak': v});
    } catch (_) {}
  }

  /// Baca teks dengan TTS Android.
  Future<bool> speak(String text) async {
    final clean = _clean(text);
    if (clean.isEmpty) return false;
    try {
      final ok = await _ch.invokeMethod<bool>('run', {'action': 'native:tts', 'text': clean});
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _ch.invokeMethod('run', {'action': 'native:tts_stop'});
    } catch (_) {}
  }

  /// Dengarkan suara user (STT Android). Mengembalikan teks atau null.
  Future<String?> listen() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('run',
          {'action': 'native:speech_recognize'});
      final t = (r?['text'] ?? '').toString().trim();
      return t.isEmpty ? null : t;
    } catch (_) {
      return null;
    }
  }

  String _clean(String text) {
    var t = text
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
        .replaceAll(RegExp(r'[#*_`>\[\]()!]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > 1200) t = '${t.substring(0, 1200)}…';
    return t;
  }
}

/// Tombol dengar jawaban (Read Aloud) gaya ChatGPT.
class ReadAloudButton extends StatefulWidget {
  const ReadAloudButton({super.key, required this.text});
  final String text;

  @override
  State<ReadAloudButton> createState() => _ReadAloudButtonState();
}

class _ReadAloudButtonState extends State<ReadAloudButton> {
  bool _speaking = false;

  Future<void> _toggle() async {
    if (_speaking) {
      await VoiceService.instance.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    setState(() => _speaking = true);
    final ok = await VoiceService.instance.speak(widget.text);
    if (!mounted) return;
    setState(() => _speaking = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('TTS tidak tersedia di perangkat ini'),
          duration: Duration(seconds: 2)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: _toggle,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_speaking ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
              size: 13, color: _speaking ? Ag.violet : Ag.dimmer),
          const SizedBox(width: 4),
          Text(_speaking ? 'berhenti' : 'dengar',
              style: TextStyle(
                  fontSize: 10, color: _speaking ? Ag.violet : Ag.dimmer)),
        ]),
      ),
    );
  }
}

/// Tombol mikrofon (Voice mode): tahan untuk bicara → teks masuk ke composer.
class MicButton extends StatefulWidget {
  const MicButton({super.key, required this.onText});
  final void Function(String text) onText;

  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> {
  bool _listening = false;

  Future<void> _press() async {
    if (_listening) return;
    setState(() => _listening = true);
    final t = await VoiceService.instance.listen();
    if (!mounted) return;
    setState(() => _listening = false);
    if (t == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Suara tidak dikenali / izin mikrofon belum ada'),
          duration: Duration(seconds: 2)));
      return;
    }
    widget.onText(t);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey('composer-mic'),
      tooltip: 'Bicara (voice)',
      onPressed: _press,
      icon: Icon(_listening ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
          size: 21),
      color: _listening ? Ag.violet : Ag.dim,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      padding: EdgeInsets.zero,
    );
  }
}
