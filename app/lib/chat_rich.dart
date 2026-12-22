import 'package:flutter/material.dart';

import 'app_automation_ui.dart';
import 'artifacts_v400.dart';
import 'attachment_view.dart';
import 'command_card.dart';
import 'markdown_view.dart';
import 'models.dart';
import 'theme.dart';

/// Rich Chat — pengalaman multimodal: markdown kaya, blok kode interaktif,
/// kartu artifact, pratinjau gambar, tabel terstruktur, detail eksekusi
/// yang bisa dibuka-tutup, approval interaktif, dan error yang jelas.
///
/// Prinsip: hanya render komponen yang benar-benar didukung isi pesan.
class RichChatRenderer extends StatelessWidget {
  const RichChatRenderer({
    super.key,
    required this.bubble,
    this.onOpenArtifact,
    this.onApproval,
    this.thinkingWidget,
    this.actions,
    this.summary = '',
    this.native = false,
  });

  final Bubble bubble;
  final void Function(Artifact a)? onOpenArtifact;
  final void Function(String approvalId, bool allow, {bool always})? onApproval;
  final Widget? thinkingWidget;
  final Widget? actions;
  final String summary;

  /// True = tampilan minimal (Native Chat): tanpa kartu dekoratif.
  final bool native;

  @override
  Widget build(BuildContext context) {
    switch (bubble.kind) {
      case BubbleKind.tool:
        if (bubble.tool == 'app') {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              automationFromBubble(
                argsPreview: bubble.argsPreview,
                output: bubble.output,
                pending: bubble.pending,
                ok: bubble.ok,
              ),
              if (!bubble.pending)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12, left: 31),
                  child: CommandCard(bubble: bubble, defaultOpen: false),
                ),
            ],
          );
        }
        return CommandCard(bubble: bubble, defaultOpen: true);
      case BubbleKind.approval:
        return _approvalCard(context);
      case BubbleKind.error:
        return _errorCard(context);
      case BubbleKind.notice:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(bubble.text,
              style: const TextStyle(fontSize: 11.5, color: Ag.dimmer)),
        );
      default:
        return _agentRich(context);
    }
  }

  Widget _errorCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Ag.danger.withOpacity(.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Ag.danger.withOpacity(.45)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.error_outline_rounded, size: 16, color: Ag.danger),
        const SizedBox(width: 8),
        Expanded(
          child: SelectableText(bubble.text,
              style: const TextStyle(fontSize: 12.5, color: Ag.danger, height: 1.45)),
        ),
      ]),
    );
  }

  Widget _approvalCard(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Ag.clay.withOpacity(.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Ag.clay.withOpacity(.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.shield_outlined, size: 15, color: Ag.clay),
          const SizedBox(width: 6),
          Text('Izin diperlukan: ${bubble.tool}',
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w700, color: Ag.text)),
          const Spacer(),
          if (bubble.risk.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Ag.riskColor(bubble.risk).withOpacity(.18),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(bubble.risk,
                  style: TextStyle(
                      fontSize: 9.5,
                      fontFamily: Ag.mono,
                      color: Ag.riskColor(bubble.risk))),
            ),
        ]),
        if (bubble.argsPreview.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(bubble.argsPreview,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: Ag.mono, fontSize: 11, color: Ag.dim)),
          ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: onApproval == null
                  ? null
                  : () => onApproval!(bubble.approvalId, false),
              style: OutlinedButton.styleFrom(
                  foregroundColor: Ag.danger, side: const BorderSide(color: Ag.line)),
              child: const Text('Tolak', style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: onApproval == null
                  ? null
                  : () => onApproval!(bubble.approvalId, true),
              style: FilledButton.styleFrom(backgroundColor: Ag.violet),
              child: const Text('Izinkan', style: TextStyle(fontSize: 12)),
            ),
          ),
        ]),
        if (onApproval != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => onApproval!(bubble.approvalId, true, always: true),
              child: const Text('Selalu izinkan tool ini',
                  style: TextStyle(fontSize: 11.5, color: Ag.dim)),
            ),
          ),
      ]),
    );
  }

  Widget _agentRich(BuildContext context) {
    final arts = extractArtifactsLocal(bubble.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (thinkingWidget != null) thinkingWidget!,
          if (bubble.attachments.isNotEmpty)
            _imageGrid(context, bubble.attachments),
          if (bubble.text.isNotEmpty) MarkdownView(bubble.text),
          if (!bubble.pending && arts.isNotEmpty)
            ...arts.map((a) => ArtifactCard(
                  artifact: a,
                  onOpen: () => onOpenArtifact?.call(a),
                )),
          if (summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(summary,
                  style: const TextStyle(
                      fontFamily: Ag.mono, fontSize: 9.5, color: Ag.dimmer)),
            ),
          if (actions != null) Padding(padding: const EdgeInsets.only(top: 6), child: actions!),
        ],
      ),
    );
  }

  Widget _imageGrid(BuildContext context, List<dynamic> items) {
    final list = items.whereType<dynamic>().toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AttachmentStrip(items: list.cast(), maxHeight: 220),
    );
  }
}
