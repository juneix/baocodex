import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/lucide_icon.dart';
import 'quota_panel.dart';

/// 侧边栏「额度」底部弹窗：按 provider 直接展开展示账号额度进度条。
Future<void> showQuotaSheet(
  BuildContext context,
  AppState state, {
  required String desktopId,
  String? sessionId,
  String? provider,
  String? title,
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
  final hasTarget = provider == null
      ? controller.hasCache
      : controller.providerIds.contains(provider);
  // 有缓存时直接展示上次结果，只有用户点击右上角刷新图标或无缓存时才请求。
  if (!hasTarget) controller.load(provider: provider);
  final sheetTitle =
      title ??
      (provider == null
          ? state.tr('额度用量', 'Usage quota')
          : QuotaController.providerLabel(state, provider));
  try {
    await showBottomSheetPanel<void>(
      context,
      title: sheetTitle,
      closeLabel: state.tr('关闭', 'Close'),
      size: SheetSize.medium,
      actions: [
        ListenableBuilder(
          listenable: controller,
          builder: (_, _) => IconButton(
            tooltip: state.tr('刷新额度数据', 'Refresh quota'),
            onPressed: controller.busy
                ? null
                : () {
                    state.haptic('selection');
                    controller.load(provider: provider, refresh: true);
                  },
            icon: controller.busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const LucideIcon('refresh-cw', size: 18),
          ),
        ),
      ],
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: ListenableBuilder(
          listenable: controller,
          builder: (ctx, _) {
            final allIds = controller.providerIds;
            final ids = provider != null && allIds.contains(provider)
                ? [provider]
                : allIds;
            if (ids.isEmpty) {
              final fallback = provider ?? 'Antigravity';
              return QuotaPanel(
                controller: controller,
                provider: fallback,
                title: fallback,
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
