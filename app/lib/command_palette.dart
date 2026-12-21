import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'theme.dart';

/// Palet perintah (Command Palette) — pola yang dipakai VS Code, Raycast,
/// dan LobeChat: satu pintu untuk semua aksi, dengan pencarian dan pintasan.
class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.actions});

  final List<PaletteAction> actions;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class PaletteAction {
  const PaletteAction({
    required this.id,
    required this.title,
    required this.icon,
    this.hint = '',
    this.group = 'Aksi',
  });

  final String id;
  final String title;
  final String hint;
  final IconData icon;
  final String group;
}

Future<String?> showCommandPalette(
    BuildContext context, List<PaletteAction> actions) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Ag.bgRaised,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Ds.rLg)),
    ),
    builder: (_) => CommandPalette(actions: actions),
  );
}

class _CommandPaletteState extends State<CommandPalette> {
  final _ctl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  List<PaletteAction> get _shown {
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return widget.actions;
    return widget.actions.where((a) {
      return a.title.toLowerCase().contains(q) ||
          a.hint.toLowerCase().contains(q) ||
          a.group.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final shown = _shown;
    return SafeArea(
      child: SizedBox(
        height: h * .70,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              decoration: BoxDecoration(
                color: Ag.lineHi,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: TextField(
                controller: _ctl,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'ketik aksi… (mis. cari, model, ekspor)',
                  prefixIcon: Icon(Icons.bolt_rounded, size: 16, color: Ag.violet),
                  prefixIconConstraints:
                      BoxConstraints(minWidth: 34, minHeight: 34),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(
                      child: Text('tidak ada aksi yang cocok',
                          style: TextStyle(fontSize: 12, color: Ag.dimmer)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final a = shown[i];
                        return Pressable(
                          onTap: () => Navigator.of(context).pop(a.id),
                          borderRadius: Ds.brSm,
                          child: Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 1),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 11),
                            child: Row(
                              children: [
                                Icon(a.icon, size: 16, color: Ag.dim),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(a.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 12.5, color: Ag.text)),
                                      if (a.hint.isNotEmpty)
                                        Text(a.hint,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Ag.dimmer)),
                                    ],
                                  ),
                                ),
                                Text(a.group,
                                    style: const TextStyle(
                                        fontFamily: Ag.mono,
                                        fontSize: 8.5,
                                        color: Ag.dimmer)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
