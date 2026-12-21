import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'theme.dart';

/// Bilah pencarian di dalam percakapan.
///
/// Menampilkan jumlah hasil dan tombol naik/turun untuk berpindah antar
/// kemunculan. Penyorotan dilakukan di lapisan pesan (lihat `_MessageRow`).
class ChatSearchBar extends StatelessWidget {
  const ChatSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onClose,
    this.hits = 0,
    this.current = 0,
    this.onPrev,
    this.onNext,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  /// Jumlah pesan yang cocok.
  final int hits;

  /// Indeks hasil aktif (1-based; 0 = belum ada).
  final int current;

  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final ada = controller.text.trim().isNotEmpty;
    return Container(
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(bottom: BorderSide(color: Ag.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(
                hintText: 'cari di percakapan…',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                prefixIcon: Icon(Icons.search, size: 15, color: Ag.dimmer),
                prefixIconConstraints:
                    BoxConstraints(minWidth: 30, minHeight: 30),
              ),
              onChanged: onChanged,
            ),
          ),
          if (ada) ...[
            const SizedBox(width: 6),
            Text(
              hits == 0 ? 'tidak ada' : '$current/$hits',
              style: TextStyle(
                fontFamily: Ag.mono,
                fontSize: 9.5,
                color: hits == 0 ? Ag.danger : Ag.dimmer,
              ),
            ),
            _navBtn(Icons.keyboard_arrow_up_rounded, onPrev, 'Sebelumnya'),
            _navBtn(Icons.keyboard_arrow_down_rounded, onNext, 'Berikutnya'),
          ],
          Pressable(
            onTap: onClose,
            borderRadius: Ds.brSm,
            child: const Padding(
              padding: EdgeInsets.all(6),
              child: Icon(Icons.close_rounded, size: 17, color: Ag.dim),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navBtn(IconData icon, VoidCallback? onTap, String tip) {
    final on = onTap != null;
    return Tooltip(
      message: tip,
      child: Pressable(
        onTap: onTap,
        borderRadius: Ds.brSm,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 18, color: on ? Ag.dim : Ag.dimmer),
        ),
      ),
    );
  }
}
