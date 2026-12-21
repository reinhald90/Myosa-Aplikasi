import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'myosa_drawer.dart';
import 'theme.dart';

/// Rail navigasi ikon di sisi, ala Hermes/Antigravity: destinasi utama
/// (Chat, Agent, Files, Terminal, Phone) selalu terlihat dan bisa langsung
/// disentuh, tanpa harus membuka drawer dulu. Drawer tetap ada untuk riwayat
/// percakapan, infrastruktur, dan konfigurasi.
class IconRail extends StatelessWidget {
  const IconRail({
    super.key,
    required this.active,
    required this.onTap,
    required this.onOpenDrawer,
    this.online = false,
  });

  final NavTarget active;
  final ValueChanged<NavTarget> onTap;
  final VoidCallback onOpenDrawer;
  final bool online;

  static const _items = [
    (NavTarget.newChat, Icons.chat_bubble_outline, 'Chat'),
    (NavTarget.agent, Icons.memory_outlined, 'Agent'),
    (NavTarget.files, Icons.folder_outlined, 'Files'),
    (NavTarget.terminal, Icons.code_outlined, 'Term'),
    (NavTarget.phone, Icons.phone_android_outlined, 'Phone'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 58,
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(right: BorderSide(color: Ag.line)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 4),
          Pressable(
            onTap: onOpenDrawer,
            borderRadius: Ds.brMd,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Icon(Icons.menu, size: 20, color: Ag.dim),
            ),
          ),
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: Ag.line,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 2),
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final it in _items) _railItem(it.$2, it.$3, it.$1),
              ],
            ),
          ),
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: online ? Ag.sage : Ag.dimmer,
            ),
          ),
        ],
      ),
    );
  }

  Widget _railItem(IconData icon, String label, NavTarget target) {
    final isActive = active == target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 7),
      child: Semantics(
        button: true,
        selected: isActive,
        label: label,
        child: Pressable(
          onTap: () => onTap(target),
          borderRadius: Ds.brMd,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: isActive ? Ag.violet.withOpacity(.14) : Colors.transparent,
              borderRadius: Ds.brMd,
              border: Border.all(
                color: isActive ? Ag.violet.withOpacity(.30) : Colors.transparent,
              ),
            ),
            child: Column(
              children: [
                Icon(icon, size: 19, color: isActive ? Ag.violet : Ag.dim),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? Ag.violet : Ag.dimmer,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
