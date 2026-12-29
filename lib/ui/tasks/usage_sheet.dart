import 'package:flutter/material.dart';

import '../../chat/chat_models.dart';
import '../../link/chat_codec.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/mobile_widgets.dart';
import 'context_usage.dart';
import 'quota_panel.dart';

class _SessionTokenStats {
  const _SessionTokenStats({
    this.turns = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.costUsd = 0,
    this.avgSpeed = 0,
    this.speedSamples = 0,
  });

  final int turns;
  final int inputTokens;
  final int outputTokens;
  final double costUsd;
  final double avgSpeed;
  final int speedSamples;

  int get totalTokens => inputTokens + outputTokens;

  static _SessionTokenStats fromBuffer(Iterable<Object?> items) {
    var turns = 0;
    var input = 0;
    var output = 0;
    var cost = 0.0;
    var speedSum = 0.0;
    var speedCount = 0;
    for (final raw in items) {
      final item = ChatCodec.decode(raw);
      if (item is UserMessageItem && item.usage != null) {
        final usage = item.usage!;
        turns++;
        input += usage.inputTokens ?? 0;
        output += usage.outputTokens ?? 0;
        cost += usage.costUsd ?? 0;
        if (usage.tokensPerSecond != null && usage.tokensPerSecond! > 0) {
          speedSum += usage.tokensPerSecond!;
          speedCount++;
        }
      }
    }
    return _SessionTokenStats(
      turns: turns,
      inputTokens: input,
      outputTokens: output,
      costUsd: cost,
      avgSpeed: speedCount > 0 ? speedSum / speedCount : 0,
      speedSamples: speedCount,
    );
  }
}

String _fmtTokens(int tokens) {
  if (tokens >= 1000000) return '${(tokens / 1000000).toStringAsFixed(1)}M';
  if (tokens >= 1000) return '${(tokens / 1000).toStringAsFixed(1)}K';
  return '$tokens';
}

/// 侧边栏「用量 → 会话统计」底部弹窗：汇聚当前会话已加载轮次与本机已同步对话。
Future<void> showSessionUsageSheet(
  BuildContext context,
  AppState state, {
  String? desktopId,
  String? sessionId,
}) => showBottomSheetPanel<void>(
  context,
  title: state.tr('会话统计', 'Session usage'),
  closeLabel: state.tr('关闭', 'Close'),
  size: SheetSize.large,
  builder: (sheetContext) {
    final buffer = desktopId != null && sessionId != null
        ? state.peekBuffer(desktopId, sessionId)
        : null;
    final current = buffer == null
        ? const _SessionTokenStats()
        : _SessionTokenStats.fromBuffer(buffer.items);
    final ctx = ContextUsage.parse(buffer?.context);

    var cachedCount = 0;
    var cachedIn = 0;
    var cachedOut = 0;
    var cachedCost = 0.0;
    for (final s in state.sessions) {
      if (desktopId != null && s.desktopId != desktopId) continue;
      final b = state.peekBuffer(s.desktopId, s.session.id);
      if (b == null || b.items.isEmpty) continue;
      final st = _SessionTokenStats.fromBuffer(b.items);
      if (st.totalTokens == 0 && st.turns == 0) continue;
      cachedCount++;
      cachedIn += st.inputTokens;
      cachedOut += st.outputTokens;
      cachedCost += st.costUsd;
    }

    Widget statTile(String label, String value, {String? sub}) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(sheetContext).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: MobileTheme.metaStyleOf(sheetContext),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            if (sub != null) ...[
              const SizedBox(height: 2),
              Text(sub, style: MobileTheme.metaStyleOf(sheetContext)),
            ],
          ],
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (buffer != null) ...[
          Text(
            state.tr('当前会话（已同步轮次）', 'Current session (synced turns)'),
            style: MobileTheme.metaStyleOf(sheetContext),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              statTile(
                state.tr('总 Token', 'Total tokens'),
                _fmtTokens(current.totalTokens),
                sub:
                    '${state.tr('入', 'In')} ${_fmtTokens(current.inputTokens)} · ${state.tr('出', 'Out')} ${_fmtTokens(current.outputTokens)}',
              ),
              const SizedBox(width: 8),
              statTile(
                state.tr('轮次 / 费用', 'Turns / Cost'),
                '${current.turns}',
                sub: current.costUsd > 0
                    ? '\$${current.costUsd.toStringAsFixed(3)}'
                    : state.tr('无费用数据', 'No cost data'),
              ),
            ],
          ),
          if (current.speedSamples > 0) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                statTile(
                  state.tr('平均速度', 'Avg speed'),
                  '${current.avgSpeed.round()} tok/s',
                ),
              ],
            ),
          ],
          if (ctx != null) ...[
            const SizedBox(height: 16),
            Text(
              state.tr(
                '当前上下文窗口（${ctx.percent}%）',
                'Current context window (${ctx.percent}%)',
              ),
              style: MobileTheme.metaStyleOf(sheetContext),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ctx.fraction,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 6),
            for (final (part, tokens) in ctx.parts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(contextPartLabel(state, part))),
                    Text(
                      _fmtTokens(tokens),
                      style: MobileTheme.metaStyleOf(sheetContext),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 16),
        ],
        GroupCard(
          children: [
            ListTile(
              title: Text(
                state.tr(
                  '本机已同步对话汇总（$cachedCount 个）',
                  'Synced sessions summary ($cachedCount)',
                ),
              ),
              subtitle: Text(
                cachedCount == 0
                    ? state.tr(
                        '打开过对话后会自动累计显示在这里。',
                        'Open conversations to accumulate usage here.',
                      )
                    : '${state.tr('入', 'In')} ${_fmtTokens(cachedIn)} · ${state.tr('出', 'Out')} ${_fmtTokens(cachedOut)}'
                          '${cachedCost > 0 ? ' · \$${cachedCost.toStringAsFixed(3)}' : ''}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          state.tr(
            '注：桌面端暂未向手机开放全量历史 UsageLedger 接口，此处仅统计已同步到本机的会话记录。',
            'Note: full desktop UsageLedger history is not yet exposed to mobile; only synced sessions are counted here.',
          ),
          style: MobileTheme.metaStyleOf(sheetContext),
        ),
      ],
    );
  },
);

/// 侧边栏「用量 → Antigravity 额度」底部弹窗：直接复用现有 [QuotaPanel]。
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
  controller.load();
  try {
    await showBottomSheetPanel<void>(
      context,
      title: state.tr('Antigravity / 账号额度', 'Account quota'),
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
