import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'myosa_drawer.dart';
import 'theme.dart';

/// Navigasi utama aplikasi.
///
/// Dua bentuk:
///  * **Rail** (layar lebar >= 700px): deretan ikon + label di sisi kiri.
///  * **Bottom bar** (ponsel): 4 tab utama + tombol "Lainnya" yang membuka
///    lembar berisi semua tujuan lain.
///
/// Tujuan utama: Chat, Agent, Files, Phone. Sisanya masuk "Lainnya".
class AppNav {
  const AppNav._();

  /// v2.0.0: semua navigasi (Chat, Agent, Files, Term, Phone) ada di drawer.
  static const List<NavItem> utama = [
    NavItem(NavTarget.newChat, Icons.chat_bubble_outline, Icons.chat_bubble, 'Chat'),
    NavItem(NavTarget.agent, Icons.memory_outlined, Icons.memory, 'Agent'),
    NavItem(NavTarget.files, Icons.folder_outlined, Icons.folder, 'Files'),
    NavItem(NavTarget.terminal, Icons.code_outlined, Icons.code, 'Term'),
    NavItem(NavTarget.phone, Icons.phone_android_outlined, Icons.phone_android, 'Phone'),
  ];

  static const List<NavItem> lain = [
    NavItem(NavTarget.terminal, Icons.code_outlined, Icons.code, 'Terminal'),
    NavItem(NavTarget.vps, Icons.dns_outlined, Icons.dns, 'VPS Server'),
    NavItem(NavTarget.provider, Icons.tune_outlined, Icons.tune, 'Provider'),
    NavItem(NavTarget.settings, Icons.settings_outlined, Icons.settings, 'Pengaturan'),
    NavItem(NavTarget.about, Icons.info_outline, Icons.info, 'Tentang'),
    NavItem(NavTarget.chatHistory, Icons.history, Icons.history, 'Riwayat'),
  ];
}

class NavItem {
  const NavItem(this.target, this.icon, this.iconActive, this.label);
  final NavTarget target;
  final IconData icon;
  final IconData iconActive;
  final String label;
}

/// Rail navigasi kiri untuk layar lebar.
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

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(right: BorderSide(color: Ag.line)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 6),
          Pressable(
            onTap: onOpenDrawer,
            borderRadius: Ds.brMd,
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Icon(Icons.menu, size: 20, color: Ag.dim),
            ),
          ),
          const SizedBox(height: 6),
          const Divider(color: Ag.line, height: 1, indent: 14, endIndent: 14),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 6),
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final it in AppNav.utama) _railItem(it),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                  child: Divider(color: Ag.line, height: 1),
                ),
                for (final it in AppNav.lain) _railItem(it),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: online ? Ag.sage : Ag.dimmer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _railItem(NavItem it) {
    final isActive = active == it.target;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
      child: Semantics(
        button: true,
        selected: isActive,
        label: it.label,
        child: Pressable(
          onTap: () => onTap(it.target),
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
                Icon(isActive ? it.iconActive : it.icon,
                    size: 19, color: isActive ? Ag.violet : Ag.dim),
                const SizedBox(height: 4),
                Text(
                  it.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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

/// Navigasi bawah untuk ponsel: 4 tab utama + "Lainnya".
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.active,
    required this.onTap,
  });

  final NavTarget active;
  final ValueChanged<NavTarget> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Ag.bgRaised,
        border: Border(top: BorderSide(color: Ag.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (final it in AppNav.utama) Expanded(child: _tab(it)),
              Expanded(child: _more(context)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(NavItem it) {
    final on = active == it.target;
    return Semantics(
      button: true,
      selected: on,
      label: it.label,
      child: Pressable(
        onTap: () => onTap(it.target),
        borderRadius: Ds.brSm,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(on ? it.iconActive : it.icon, size: 21,
                color: on ? Ag.violet : Ag.dim),
            const SizedBox(height: 3),
            Text(
              it.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                color: on ? Ag.violet : Ag.dimmer,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _more(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Lainnya',
      child: Pressable(
        onTap: () => _showMore(context),
        borderRadius: Ds.brSm,
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.grid_view_rounded, size: 21, color: Ag.dim),
            SizedBox(height: 3),
            Text('Lainnya',
                style: TextStyle(fontSize: 10, color: Ag.dimmer)),
          ],
        ),
      ),
    );
  }

  void _showMore(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Ag.bgRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: const BoxDecoration(
                color: Ag.lineHi,
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
            ),
            for (final it in AppNav.lain)
              Pressable(
                onTap: () {
                  Navigator.of(context).pop();
                  onTap(it.target);
                },
                borderRadius: Ds.brSm,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  child: Row(
                    children: [
                      Icon(it.icon, size: 18, color: Ag.dim),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(it.label,
                            style: const TextStyle(
                                fontSize: 13, color: Ag.text)),
                      ),
                      const Icon(Icons.chevron_right, size: 15, color: Ag.dimmer),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}
