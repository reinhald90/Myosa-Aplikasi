import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_automation_ui.dart';
import 'artifacts_v400.dart';
import 'attachment_view.dart';
import 'chat_mode.dart';
import 'command_card.dart';
import 'models.dart';
import 'theme.dart';

/// Native Chat — tampilan minimal: teks bersih, markdown, blok kode, tool
/// ringkas satu baris, artifact minimal. Tanpa kartu dekoratif.
class NativeChatRenderer extends StatelessWidget {
  const NativeChatRenderer({
    super.key,
    required this.bubble,
    this.onOpenArtifact,
    this.isLastAgent = false,
    this.onRegenerate,
    this.onRetrySend,
    this.summary = '',
    this.thinkingWidget,
    this.actions,
  });

  final Bubble bubble;
  final void Function(Artifact a)? onOpenArtifact;
  final bool isLastAgent;
  final VoidCallback? onRegenerate;
  final VoidCallback? onRetrySend;
  final String summary;
  final Widget? thinkingWidget;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    switch (bubble.kind) {
      case BubbleKind.tool:
        return _nativeTool(context);
      case BubbleKind.error:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12, left: 31),
          child: Text(bubble.text,
              style: const TextStyle(fontSize: 12.5, color: Ag.danger, height: 1.45)),
        );
      case BubbleKind.notice:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(bubble.text,
              style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
        );
      case BubbleKind.approval:
        return _compactApproval(context);
      default:
        return _agentNative(context);
    }
  }

  /// Tool: satu baris ringkas `[logo] tool(args) · status`, bisa diketuk untuk
  /// membuka keluaran (memakai CommandCard yang sudah ada, ringkas).
  Widget _nativeTool(BuildContext context) {
    if (bubble.tool == 'app') {
      return automationFromBubble(
        argsPreview: bubble.argsPreview,
        output: bubble.output,
        pending: bubble.pending,
        ok: bubble.ok,
      );
    }
    return Opacity(
      opacity: 0.92,
      child: CommandCard(bubble: bubble, defaultOpen: false),
    );
  }

  Widget _compactApproval(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 31),
      child: Row(children: [
        const Icon(Icons.shield_outlined, size: 14, color: Ag.clay),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Menunggu izin: ${bubble.tool}${bubble.argsPreview.isEmpty ? '' : ' (${bubble.argsPreview})'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Ag.dim)),
        ),
      ]),
    );
  }

  Widget _agentNative(BuildContext context) {
    final blocks = ContentParser.parse(bubble.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16, left: 31),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (thinkingWidget != null) thinkingWidget!,
          if (bubble.attachments.isNotEmpty)
            AttachmentStrip(items: bubble.attachments, maxHeight: 140),
          for (final b in blocks) _block(context, b),
          if (bubble.pending && bubble.text.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: SizedBox(
                  width: 8,
                  height: 8,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: Ag.dimmer)),
            ),
          if (!bubble.pending && summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(summary,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
            ),
          if (actions != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: actions!),
        ],
      ),
    );
  }

  Widget _block(BuildContext context, ChatBlock b) {
    switch (b.kind) {
      case ChatBlockKind.code:
        return _nativeCode(context, b.text, b.lang);
      case ChatBlockKind.table:
        return _plainTable(b);
      case ChatBlockKind.image:
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('[gambar] ${b.data['url']}',
              style: const TextStyle(fontSize: 11.5, color: Ag.dim)),
        );
      case ChatBlockKind.text:
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _plainMarkdown(b.text),
        );
    }
  }

  Widget _nativeCode(BuildContext context, String code, String lang) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Ag.field,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Ag.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
          child: Row(children: [
            Text(lang.isEmpty ? 'code' : lang,
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
            const Spacer(),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Kode disalin'),
                    duration: Duration(milliseconds: 900)));
              },
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.copy_rounded, size: 13, color: Ag.dimmer),
              ),
            ),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(10),
          child: SelectableText(code,
              style: const TextStyle(
                  fontFamily: Ag.mono, fontSize: 11.5, height: 1.5, color: Ag.text)),
        ),
      ]),
    );
  }

  Widget _plainTable(ChatBlock b) {
    final rows = (b.data['rows'] as List?)?.cast<List<String>>() ?? const [];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Table(
        border: TableBorder.all(color: Ag.line),
        children: [
          for (var i = 0; i < rows.length; i++)
            TableRow(
              children: [
                for (final c in rows[i])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Text(c,
                        style: TextStyle(
                            fontSize: 11,
                            color: i == 0 ? Ag.text : Ag.dim,
                            fontWeight: i == 0 ? FontWeight.w600 : FontWeight.normal)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Markdown minimal: teks + inline code, tanpa widget dekoratif.
  Widget _plainMarkdown(String text) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'`([^`]+)`|\*\*([^*]+)\*\*');
    var cursor = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      if (m.group(1) != null) {
        spans.add(TextSpan(
            text: m.group(1),
            style: const TextStyle(
                fontFamily: Ag.mono, fontSize: 11.5, color: Ag.text)));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(
            text: m.group(2),
            style: const TextStyle(fontWeight: FontWeight.w700, color: Ag.text)));
      }
      cursor = m.end;
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return SelectableText.rich(TextSpan(
        style: const TextStyle(fontSize: 13.5, height: 1.62, color: Ag.text),
        children: spans));
  }
}
