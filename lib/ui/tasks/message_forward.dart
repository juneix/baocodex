import 'dart:ui' as ui;

import 'package:bao_link/bao_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/lucide_icon.dart';

/// 将一条或多条消息转发到指定 Bot 或其他对话（纯移动端编排，复用 `LinkMethods.send`）。
Future<void> showForwardSheet(
  BuildContext context,
  AppState state, {
  required String desktopId,
  required String sourceTitle,
  required List<String> snippets,
}) async {
  final cleaned = [
    for (final s in snippets)
      if (s.trim().isNotEmpty) s.trim(),
  ];
  if (cleaned.isEmpty) return;
  final quoted = [
    if (sourceTitle.trim().isNotEmpty) '【$sourceTitle】',
    for (final s in cleaned) '> ${s.replaceAll('\n', '\n> ')}',
  ].join('\n\n');

  final bots = state.bots.where((b) => b.desktopId == desktopId).toList();
  final sessions = state.sessions
      .where((s) => s.desktopId == desktopId)
      .take(20)
      .toList();

  final target = await showBottomSheetPanel<({String? botId, String? sessionId, String name})>(
    context,
    title: state.tr('转发到…', 'Forward to…'),
    closeLabel: state.tr('关闭', 'Close'),
    size: SheetSize.medium,
    builder: (sheetContext) => ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      children: [
        if (bots.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(
              'Bots',
              style: MobileTheme.metaStyleOf(sheetContext),
            ),
          ),
          for (final ref in bots)
            ListTile(
              leading: const LucideIcon('bot', size: 20),
              title: Text(ref.bot.name),
              onTap: () => Navigator.pop(sheetContext, (
                botId: ref.bot.id,
                sessionId: null,
                name: ref.bot.name,
              )),
            ),
        ],
        if (sessions.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(
              state.tr('最近对话', 'Recent conversations'),
              style: MobileTheme.metaStyleOf(sheetContext),
            ),
          ),
          for (final ref in sessions)
            ListTile(
              leading: const LucideIcon('message-circle', size: 20),
              title: Text(
                ref.session.title.isEmpty
                    ? state.tr('未命名对话', 'Untitled')
                    : ref.session.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(sheetContext, (
                botId: null,
                sessionId: ref.session.id,
                name: ref.session.title,
              )),
            ),
        ],
      ],
    ),
  );
  if (target == null || !context.mounted) return;
  try {
    await state.request(desktopId, LinkMethods.send, {
      if (target.botId != null) 'bot': target.botId,
      if (target.sessionId != null) 'session': target.sessionId,
      'text': quoted,
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.tr('已转发至 ${target.name}', 'Forwarded to ${target.name}'),
          ),
        ),
      );
    }
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(state.tr('转发失败，请检查电脑连接。', 'Forward failed. Check connection.')),
        ),
      );
    }
  }
}

/// 将回复正文渲染成图片卡片并保存到手机相册（复用已有 `gal` 依赖）。
Future<void> saveReplyAsImage(
  BuildContext context,
  AppState state, {
  required String text,
  String? title,
}) async {
  final boundaryKey = GlobalKey();
  final saving = ValueNotifier<bool>(false);
  await showBottomSheetPanel<void>(
    context,
    title: state.tr('复制为图片', 'Save as image'),
    closeLabel: state.tr('关闭', 'Close'),
    size: SheetSize.large,
    builder: (sheetContext) => Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: RepaintBoundary(
              key: boundaryKey,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Theme.of(sheetContext).colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Theme.of(sheetContext).colorScheme.outlineVariant,
                    width: .6,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null && title.trim().isNotEmpty) ...[
                      Text(
                        title.trim(),
                        style: Theme.of(sheetContext).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Text(
                      text.trim(),
                      style: MobileTheme.messageStyleOf(sheetContext),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'BaoCodeX',
                          style: MobileTheme.metaStyleOf(sheetContext),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: ValueListenableBuilder<bool>(
            valueListenable: saving,
            builder: (_, busy, _) => SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: busy
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const LucideIcon('image', size: 18),
                label: Text(state.tr('保存到相册', 'Save to gallery')),
                onPressed: busy
                    ? null
                    : () async {
                        saving.value = true;
                        try {
                          final boundary =
                              boundaryKey.currentContext?.findRenderObject()
                                  as RenderRepaintBoundary?;
                          if (boundary == null) return;
                          final image = await boundary.toImage(pixelRatio: 2.5);
                          final bytes = await image.toByteData(
                            format: ui.ImageByteFormat.png,
                          );
                          if (bytes == null) return;
                          await Gal.putImageBytes(
                            bytes.buffer.asUint8List(),
                            name:
                                'baocodex_${DateTime.now().millisecondsSinceEpoch}',
                          );
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  state.tr('已保存到相册', 'Saved to gallery'),
                                ),
                              ),
                            );
                          }
                        } on Object {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  state.tr('保存失败，请检查相册权限。', 'Save failed.'),
                                ),
                              ),
                            );
                          }
                        } finally {
                          saving.value = false;
                        }
                      },
              ),
            ),
          ),
        ),
      ],
    ),
  );
  saving.dispose();
}
