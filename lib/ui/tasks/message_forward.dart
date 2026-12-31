import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gal/gal.dart';

import '../../chat/chat_clipboard.dart';
import '../../chat/chat_markdown.dart';
import '../../platform/file_export.dart';
import '../../state/app_state.dart';
import '../../state/upload_file.dart';
import '../../theme/app_theme.dart';
import '../conversations/chats_tab.dart';
import '../files/local_file_preview.dart';
import '../user_message.dart';
import '../widgets/brand_status_view.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/lucide_icon.dart';
import '../widgets/mobile_widgets.dart';
import 'chat_page.dart';

/// 打开转发/外部分享的目标对话：会话切回主容器 [ChatsTab] 完整页面；
/// Bot 先清回根路由再打开，避免在旧对话上层叠加。
Future<void> _openForwardedTarget(
  BuildContext context,
  AppState state, {
  BotRef? botRef,
  SessionRef? sessionRef,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  navigator.popUntil((route) => route.isFirst);
  if (sessionRef != null) {
    ChatsTab.openSession(state, sessionRef);
    return;
  }
  if (botRef == null) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => ChatPage(
        state: state,
        desktopId: botRef.desktopId,
        sessionId: botRef.bot.session ?? 'bot:${botRef.bot.id}',
        title: botRef.bot.name,
        botId: botRef.bot.id,
      ),
    ),
  );
}

/// 接收其他应用分享/打开的文件（支持任意类型，上限 8 MiB）：
/// 先弹出目标对话选择（可预览文本格式右上角带 `view` 入口），
/// 选好后在线时直接临时上传到电脑并把 `@path` 填入输入框，离线文本则回退为代码块草稿。
Future<void> showIncomingFileForwardSheet(
  BuildContext context,
  AppState state, {
  required String name,
  String? text,
  Uint8List? bytes,
}) async {
  final hasText = text != null && text.trim().isNotEmpty;
  final hasBytes = bytes != null && bytes.isNotEmpty;
  if (!hasText && !hasBytes) return;
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  final previewable =
      hasText &&
      RegExp(
        r'^(md|markdown|mdown|mkd|txt|log|json|ya?ml|toml|xml|csv|html?|css|js|ts|jsx|tsx|dart|kt|java|py|go|rs|sh|sql|c|cpp|h)$',
      ).hasMatch(ext);

  final target =
      await showBottomSheetPanel<
        ({String desktopId, String? botId, String? sessionId, String name})
      >(
        context,
        title: state.tr('转发文件到…', 'Forward file to…'),
        closeLabel: state.tr('关闭', 'Close'),
        size: SheetSize.medium,
        actions: [
          if (previewable)
            IconButton(
              tooltip: state.tr('仅预览', 'Preview'),
              icon: const LucideIcon('view', size: 20),
              onPressed: () {
                Navigator.pop(context);
                openPage<void>(
                  context,
                  LocalFilePreviewPage(state: state, name: name, text: text),
                );
              },
            ),
        ],
        builder: (sheetContext) => ListenableBuilder(
          listenable: state,
          builder: (_, _) {
            final bots = state.bots.toList();
            final sessions = state.sessions.take(25).toList();
            if (bots.isEmpty && sessions.isEmpty) {
              final connecting = state.desktops.any(
                (d) => state.linkStatus(d.id).name == 'connecting',
              );
              final retryId = state.desktops.firstOrNull?.id;
              return BrandStatusView(
                logoSize: 56,
                connecting: connecting,
                title: connecting
                    ? state.tr('正在连接电脑', 'Connecting to computer')
                    : state.tr('无法连接电脑', 'Cannot connect to computer'),
                subtitle: connecting
                    ? state.tr('暂无对话', 'No conversations yet')
                    : null,
                retryLabel: state.tr('重试', 'Retry'),
                onRetry: retryId == null
                    ? null
                    : () => state.retryConnection(retryId),
              );
            }
            return ListView(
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
                      subtitle: Text(
                        state.desktopName(ref.desktopId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MobileTheme.metaStyleOf(sheetContext),
                      ),
                      onTap: () => Navigator.pop(sheetContext, (
                        desktopId: ref.desktopId,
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
                      subtitle: Text(
                        state.desktopName(ref.desktopId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MobileTheme.metaStyleOf(sheetContext),
                      ),
                      onTap: () => Navigator.pop(sheetContext, (
                        desktopId: ref.desktopId,
                        botId: null,
                        sessionId: ref.session.id,
                        name: ref.session.title,
                      )),
                    ),
                ],
              ],
            );
          },
        ),
      );
  if (target == null || !context.mounted) return;
  final botRef = target.botId == null
      ? null
      : state.bots
            .where(
              (b) => b.desktopId == target.desktopId && b.bot.id == target.botId,
            )
            .firstOrNull;
  final sessionRef = target.sessionId == null
      ? null
      : state.sessions
            .where(
              (s) =>
                  s.desktopId == target.desktopId &&
                  s.session.id == target.sessionId,
            )
            .firstOrNull;
  final draftKey = botRef != null
      ? 'bot:${botRef.bot.id}'
      : sessionRef?.session.id;
  if (draftKey == null) return;

  final existing = state.draft(target.desktopId, draftKey);
  String? inserted;
  if (hasBytes && state.isOnline(target.desktopId)) {
    try {
      final path = await uploadFile(
        state,
        desktop: target.desktopId,
        project: sessionRef?.session.project,
        bot: botRef?.bot.id,
        file: UploadFile(name, bytes),
      );
      inserted = '@$path';
    } on Object catch (error) {
      if (hasText) {
        inserted = '【$name】\n```$ext\n${text.trim()}\n```';
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(userMessage(state, error))),
          );
        }
        return;
      }
    }
  } else if (hasText) {
    inserted = '【$name】\n```$ext\n${text.trim()}\n```';
  } else {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.tr('电脑离线，无法临时上传文件。', 'Desktop offline. Cannot upload file.'),
          ),
        ),
      );
    }
    return;
  }

  final nextDraft = existing.trim().isEmpty
      ? '$inserted '
      : '${existing.trimRight()}\n\n$inserted ';
  await state.setDraft(target.desktopId, draftKey, nextDraft);
  if (!context.mounted) return;

  await _openForwardedTarget(
    context,
    state,
    botRef: botRef,
    sessionRef: sessionRef,
  );
}

/// 将项目里的文件路径（`@path`）转发到目标 Bot 或对话的输入框草稿。
Future<void> showFileForwardSheet(
  BuildContext context,
  AppState state, {
  required String desktopId,
  required String path,
}) async {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return;
  final bots = state.bots.where((b) => b.desktopId == desktopId).toList();
  final sessions = state.sessions
      .where((s) => s.desktopId == desktopId)
      .take(20)
      .toList();
  final target =
      await showBottomSheetPanel<
        ({String? botId, String? sessionId, String name})
      >(
        context,
        title: state.tr('转发到对话…', 'Forward to chat…'),
        closeLabel: state.tr('关闭', 'Close'),
        size: SheetSize.medium,
        builder: (sheetContext) => ListView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            if (bots.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Text('Bots', style: MobileTheme.metaStyleOf(sheetContext)),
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
  final botRef = target.botId == null
      ? null
      : state.bots
            .where((b) => b.desktopId == desktopId && b.bot.id == target.botId)
            .firstOrNull;
  final sessionRef = target.sessionId == null
      ? null
      : state.sessions
            .where(
              (s) =>
                  s.desktopId == desktopId && s.session.id == target.sessionId,
            )
            .firstOrNull;
  final draftKey = botRef != null
      ? 'bot:${botRef.bot.id}'
      : sessionRef?.session.id;
  if (draftKey == null) return;
  final existing = state.draft(desktopId, draftKey);
  final refText = '@$trimmed';
  final nextDraft = existing.trim().isEmpty
      ? '$refText '
      : '${existing.trimRight()}\n$refText ';
  await state.setDraft(desktopId, draftKey, nextDraft);
  if (!context.mounted) return;
  await _openForwardedTarget(
    context,
    state,
    botRef: botRef,
    sessionRef: sessionRef,
  );
}

/// 将一条或多条消息填入目标 Bot 或对话的输入框，避免误触直接发送。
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
  final botRef = target.botId == null
      ? null
      : state.bots
            .where((b) => b.desktopId == desktopId && b.bot.id == target.botId)
            .firstOrNull;
  final sessionRef = target.sessionId == null
      ? null
      : state.sessions
            .where(
              (s) =>
                  s.desktopId == desktopId && s.session.id == target.sessionId,
            )
            .firstOrNull;
  final draftKey = botRef != null
      ? 'bot:${botRef.bot.id}'
      : sessionRef?.session.id;
  if (draftKey == null) return;

  final existing = state.draft(desktopId, draftKey);
  final nextDraft = existing.trim().isEmpty
      ? '$quoted\n\n'
      : '${existing.trimRight()}\n\n$quoted\n\n';
  await state.setDraft(desktopId, draftKey, nextDraft);
  if (!context.mounted) return;

  await _openForwardedTarget(
    context,
    state,
    botRef: botRef,
    sessionRef: sessionRef,
  );
}

/// 将回复正文渲染成简洁的 Markdown 图片卡片，支持复制到剪贴板、分享与保存。
Future<void> saveReplyAsImage(
  BuildContext context,
  AppState state, {
  required String text,
  String? title,
  String desktopId = '',
}) async {
  final boundaryKey = GlobalKey();
  final busyAction = ValueNotifier<String?>(null);

  Future<Uint8List?> renderPng() async {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 2.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  }

  Future<void> runAction(
    BuildContext sheetContext,
    String kind,
    Future<void> Function(Uint8List png) action,
    String errorText,
  ) async {
    if (busyAction.value != null) return;
    busyAction.value = kind;
    try {
      final png = await renderPng();
      if (png == null) return;
      await action(png);
    } on Object {
      if (sheetContext.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorText)),
        );
      }
    } finally {
      busyAction.value = null;
    }
  }

  await showBottomSheetPanel<void>(
    context,
    title: state.tr('导出图片', 'Export image'),
    closeLabel: state.tr('关闭', 'Close'),
    size: SheetSize.medium,
    expandable: true,
    actions: [
      ValueListenableBuilder<String?>(
        valueListenable: busyAction,
        builder: (sheetContext, busy, _) => IconButton(
          tooltip: state.tr('分享', 'Share'),
          onPressed: busy != null
              ? null
              : () => runAction(
                  sheetContext,
                  'share',
                  (png) => shareImage(
                    'baocodex_${DateTime.now().millisecondsSinceEpoch}.png',
                    png,
                    title: state.tr('分享图片', 'Share image'),
                  ),
                  state.tr('分享失败，请重试。', 'Share failed.'),
                ),
          icon: busy == 'share'
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const LucideIcon('share', size: 20),
        ),
      ),
    ],
    builder: (sheetContext) {
      final dark = Theme.of(sheetContext).brightness == Brightness.dark;
      final paper = dark ? const Color(0xFF1E1D1B) : const Color(0xFFFAF6EE);
      final ink = dark ? const Color(0xFFE6E2DC) : const Color(0xFF2E2A25);
      final border = dark ? const Color(0xFF3E3B36) : const Color(0xFFDCD3C4);
      final muted = dark ? const Color(0xFF9E9689) : const Color(0xFF9A8F7E);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: RepaintBoundary(
                key: boundaryKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                  decoration: BoxDecoration(
                    color: paper,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border, width: .6),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title != null && title.trim().isNotEmpty) ...[
                        Text(
                          title.trim(),
                          style: Theme.of(sheetContext)
                              .textTheme
                              .titleMedium
                              ?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 10),
                        Divider(height: 1, color: border.withValues(alpha: .7)),
                        const SizedBox(height: 14),
                      ],
                      DefaultTextStyle.merge(
                        style: Theme.of(sheetContext)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: ink, height: 1.55),
                        child: ChatMarkdown(
                          state: state,
                          desktopId: desktopId,
                          text: text.trim(),
                          selectable: false,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4.5),
                            child: SvgPicture.asset(
                              'assets/icons/baocodex.svg',
                              width: 18,
                              height: 18,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            state.tr('由 BaoCodeX 生成', 'Made with BaoCodeX'),
                            style: MobileTheme.metaStyleOf(
                              sheetContext,
                              color: muted,
                            ),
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
            child: ValueListenableBuilder<String?>(
              valueListenable: busyAction,
              builder: (_, busy, _) => Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      icon: busy == 'copy'
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const LucideIcon('clipboard-copy', size: 17),
                      label: Text(state.tr('复制', 'Copy')),
                      onPressed: busy != null
                          ? null
                          : () => runAction(
                              sheetContext,
                              'copy',
                              (png) async {
                                await ChatClipboard.copyImage(
                                  png,
                                  name:
                                      'baocodex_${DateTime.now().millisecondsSinceEpoch}.png',
                                  type: 'image/png',
                                );
                                state.haptic('success');
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        state.tr(
                                          '已复制图片到剪贴板',
                                          'Image copied to clipboard',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              },
                              state.tr('复制失败，请重试。', 'Copy failed.'),
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      icon: busy == 'save'
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const LucideIcon('image-down', size: 18),
                      label: Text(state.tr('保存', 'Save')),
                      onPressed: busy != null
                          ? null
                          : () => runAction(
                              sheetContext,
                              'save',
                              (png) async {
                                await Gal.putImageBytes(
                                  png,
                                  name:
                                      'baocodex_${DateTime.now().millisecondsSinceEpoch}',
                                );
                                state.haptic('success');
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        state.tr(
                                          '已保存到相册',
                                          'Saved to gallery',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              },
                              state.tr(
                                '保存失败，请检查相册权限。',
                                'Save failed.',
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
  busyAction.dispose();
}
