import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../widgets/bottom_sheet_panel.dart';
import 'quota_panel.dart';

/// 侧边栏「Antigravity 额度」底部弹窗：直接展开展示账号额度进度条。
Future<void> showQuotaSheet(
  BuildContext context,
  AppState state, {
  required String desktopId,
  String? sessionId,
}) async {
  final effectiveSession =
      sessionId ??
      state.sessions
          .where((ref) => ref.desktopId == desktopId)
          .firstOrNull
          ?.session
          .id;
  if (effectiveSession == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          state.tr(
            '先在电脑上打开一个对话后再查看额度。',
            'Open a conversation on the desktop first to query quota.',
          ),
        ),
      ),
    );
    return;
  }
  final controller = QuotaController(state, desktopId, effectiveSession);
  // 有缓存时直接展示上次结果，只有用户点击「刷新额度数据」才重新请求。
  if (!controller.hasCache) controller.load();
  try {
    await showBottomSheetPanel<void>(
      context,
      title: state.tr('Antigravity 额度', 'Antigravity quota'),
      closeLabel: state.tr('关闭', 'Close'),
      size: SheetSize.medium,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: ListenableBuilder(
          listenable: controller,
          builder: (ctx, _) {
            final ids = controller.providerIds;
            if (ids.isEmpty) {
              return QuotaPanel(
                controller: controller,
                provider: 'Antigravity',
                title: 'Antigravity',
                alwaysExpanded: true,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ids.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  QuotaPanel(
                    controller: controller,
                    provider: ids[i],
                    title: ids[i],
                    alwaysExpanded: true,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  } finally {
    controller.dispose();
  }
}
