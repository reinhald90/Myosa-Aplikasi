import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'prompt_library.dart';
import 'theme.dart';

/// Panel pustaka prompt: pilih perintah siap pakai, tambah baru, atau hapus.
///
/// Mengembalikan `PromptItem` terpilih lewat `Navigator.pop` sehingga pemanggil
/// bisa langsung mengisinya ke kolom input.
class PromptSheet extends StatefulWidget {
  const PromptSheet({super.key});

  @override
  State<PromptSheet> createState() => _PromptSheetState();
}

class _PromptSheetState extends State<PromptSheet> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await PromptLibrary.instance.load();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _add() async {
    final titleCtl = TextEditingController();
    final bodyCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Ag.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rMd)),
        title: const Text('Prompt baru', style: TextStyle(fontSize: 14)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtl,
              autofocus: true,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(hintText: 'judul singkat'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: bodyCtl,
              minLines: 3,
              maxLines: 6,
              style: const TextStyle(fontSize: 12.5),
              decoration: const InputDecoration(hintText: 'isi perintah…'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal', style: TextStyle(color: Ag.dim)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Simpan', style: TextStyle(color: Ag.violet)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (bodyCtl.text.trim().isEmpty) return;
    await PromptLibrary.instance.add(titleCtl.text, bodyCtl.text);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _delete(int i) async {
    await PromptLibrary.instance.remove(i);
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final items = PromptLibrary.instance.items;

    return SafeArea(
      child: SizedBox(
        height: h * .68,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: Ag.lineHi,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 10, 6),
              child: Row(
                children: [
                  const Text('Pustaka prompt',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Ag.text)),
                  const SizedBox(width: 8),
                  Text('${items.length}',
                      style: const TextStyle(
                          fontFamily: Ag.mono,
                          fontSize: 9.5,
                          color: Ag.dimmer)),
                  const Spacer(),
                  Pressable(
                    onTap: _add,
                    borderRadius: Ds.brSm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: Ag.violet.withOpacity(.12),
                        borderRadius: Ds.brSm,
                        border: Border.all(color: Ag.violet.withOpacity(.30)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_rounded, size: 13, color: Ag.violet),
                          SizedBox(width: 4),
                          Text('baru',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Ag.violet)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Ag.violet),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final it = items[i];
                        return Pressable(
                          onTap: () => Navigator.of(context).pop(it),
                          borderRadius: Ds.brMd,
                          child: Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 2),
                            padding: const EdgeInsets.fromLTRB(11, 10, 6, 10),
                            decoration: BoxDecoration(
                              color: Ag.panel,
                              borderRadius: Ds.brMd,
                              border: Border.all(color: Ag.line),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(it.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: Ag.text)),
                                      const SizedBox(height: 2),
                                      Text(it.body,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              height: 1.35,
                                              color: Ag.dimmer)),
                                    ],
                                  ),
                                ),
                                Pressable(
                                  onTap: () => _delete(i),
                                  borderRadius: Ds.brSm,
                                  child: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.delete_outline,
                                        size: 15, color: Ag.dimmer),
                                  ),
                                ),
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
