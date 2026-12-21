import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

/// Render markdown untuk jawaban agent, dengan blok kode yang bisa disalin.
class MarkdownView extends StatelessWidget {
  const MarkdownView(this.text, {super.key, this.compact = false});
  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: text,
      selectable: true,
      styleSheet: myosaMarkdownStyle(compact: compact),
      builders: {'code': _CodeBuilder()},
      onTapLink: (text, href, title) async {
        if (href == null) return;
        final uri = Uri.tryParse(href);
        if (uri == null) return;
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Tidak bisa membuka $href')),
            );
          }
        }
      },
    );
  }
}

/// Blok kode: header bahasa + tombol salin.
///
/// `code` bisa berarti dua hal di markdown: span inline pendek (`` `x` ``,
/// biasa dipakai untuk menyebut nama file/variabel di tengah kalimat) atau
/// blok kode berpagar (``` ``` ```). flutter_markdown memanggil builder ini
/// untuk KEDUANYA — kalau tidak dibedakan, tiap sebutan singkat ikut jadi
/// kartu kode penuh dan merusak alur teks (list jadi berantakan). Jadi:
/// hanya span yang benar-benar multi-baris atau punya tag bahasa eksplisit
/// (```dart) yang dijadikan kartu; sisanya dibiarkan `null` supaya jatuh
/// balik ke gaya inline bawaan (`styleSheet.code`, tetap monospace + latar
/// halus, tapi menyatu dengan baris teks).
class _CodeBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfter(element, TextStyle? preferredStyle) {
    final code = element.textContent;
    final lang = _lang(element);
    final isBlock = code.contains('\n') || lang.isNotEmpty;
    if (!isBlock) return null;
    return _CodeBlock(code: code, lang: lang);
  }

  String _lang(element) {
    final cls = element.attributes['class'];
    if (cls == null) return '';
    return cls.replaceFirst('language-', '');
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, required this.lang});
  final String code;
  final String lang;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Ag.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Ag.line)),
            ),
            child: Row(
              children: [
                Text(lang.isEmpty ? 'code' : lang,
                    style: const TextStyle(
                        fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(3),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Kode disalin'),
                          duration: Duration(milliseconds: 900)),
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.copy_rounded, size: 13, color: Ag.dimmer),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(10),
            child: Text(code,
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 11.5, height: 1.5, color: Ag.text)),
          ),
        ],
      ),
    );
  }
}

/// Stylesheet markdown Myosa (dipakai MarkdownView dan diuji langsung).
///
/// Semua teks memakai Inter; hanya blok kode yang memakai monospace.
MarkdownStyleSheet myosaMarkdownStyle({bool compact = false}) =>
    MarkdownStyleSheet(

        p: TextStyle(fontFamily: 'Inter', fontSize: compact ? 12.5 : 13.5, height: 1.62, color: Ag.text),
        h1: const TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w700, color: Ag.text),
        h2: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700, color: Ag.text),
        h3: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: FontWeight.w600, color: Ag.text),
        listBullet: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: Ag.dim, height: 1.5),
        code: const TextStyle(
          fontFamily: Ag.mono, fontSize: 11.5, color: Ag.text, backgroundColor: Ag.field),
        codeblockDecoration: BoxDecoration(
          color: Ag.field,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Ag.line),
        ),
        codeblockPadding: const EdgeInsets.all(10),
        blockquote: const TextStyle(fontFamily: 'Inter', color: Ag.dim, fontSize: 12.5),
        blockquoteDecoration: const BoxDecoration(
          border: Border(left: BorderSide(color: Ag.accentSoft, width: 2)),
        ),
        horizontalRuleDecoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Ag.line)),
        ),
        a: const TextStyle(fontFamily: 'Inter', color: Ag.violet, decoration: TextDecoration.none),
        strong: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, color: Ag.text),
        em: const TextStyle(fontFamily: 'Inter', fontStyle: FontStyle.italic, color: Ag.dim),
        tableHead: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 11.5, color: Ag.text),
        tableBody: const TextStyle(fontFamily: 'Inter', fontSize: 11.5, color: Ag.dim),
        tableBorder: TableBorder.all(color: Ag.line),
        blockSpacing: 8
    );
