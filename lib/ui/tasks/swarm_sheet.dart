import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../conversations/open_conversation.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/lucide_icon.dart';

/// 蜂群（Swarm）成员与公告板底部弹窗（对应桌面端 `orchestrator.snapshot` 等 RPC）。
Future<void> showSwarmSheet(
  BuildContext context,
  AppState state, {
  required String desktopId,
  required String sessionId,
}) => showBottomSheetPanel<void>(
  context,
  title: state.tr('蜂群（Swarm）', 'Swarm'),
  closeLabel: state.tr('关闭', 'Close'),
  size: SheetSize.medium,
  expandable: true,
  builder: (_) => _SwarmSheetBody(
    state: state,
    desktopId: desktopId,
    sessionId: sessionId,
  ),
);

class _SwarmSheetBody extends StatefulWidget {
  const _SwarmSheetBody({
    required this.state,
    required this.desktopId,
    required this.sessionId,
  });

  final AppState state;
  final String desktopId;
  final String sessionId;

  @override
  State<_SwarmSheetBody> createState() => _SwarmSheetBodyState();
}

class _SwarmSheetBodyState extends State<_SwarmSheetBody> {
  Map<String, Object?>? _snap;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.state.request(
        widget.desktopId,
        'orchestrator.snapshot',
        {'session': widget.sessionId},
      );
      if (!mounted) return;
      setState(() {
        _snap = raw is Map ? Map<String, Object?>.from(raw) : null;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = widget.state.tr(
          '当前电脑或会话暂不支持 Swarm 面板。',
          'Swarm board is unavailable for this desktop or session.',
        );
      });
    }
  }

  Future<void> _stopMember(String name) async {
    widget.state.haptic('tap');
    try {
      await widget.state.request(
        widget.desktopId,
        'orchestrator.stopMember',
        {'session': widget.sessionId, 'name': name},
      );
      await _load();
    } on Object {
      // 忽略单次停止异常，界面由下次刷新纠正。
    }
  }

  Future<void> _retryCoordinator() async {
    widget.state.haptic('tap');
    try {
      await widget.state.request(
        widget.desktopId,
        'orchestrator.retryCoordinator',
        {'session': widget.sessionId},
      );
      await _load();
    } on Object {
      // 忽略单次重试异常，界面由下次刷新纠正。
    }
  }

  Color _statusColor(BuildContext context, String status) {
    final s = MobileTheme.statusColorsOf(context);
    return switch (status) {
      'running' || 'working' => s.info,
      'done' || 'idle' || 'completed' => s.success,
      'blocked' || 'failed' || 'error' => Theme.of(context).colorScheme.error,
      'waiting' => s.warning,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final colors = Theme.of(context).colorScheme;
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final snap = _snap;
    if (_error != null || snap == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error ?? state.tr('暂无 Swarm 记录。', 'No Swarm activity yet.'),
                textAlign: TextAlign.center,
                style: MobileTheme.hintStyleOf(context),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const LucideIcon('refresh-cw', size: 16),
                label: Text(state.tr('重试', 'Retry')),
              ),
            ],
          ),
        ),
      );
    }

    final members = (snap['members'] as List? ?? []).whereType<Map>().toList();
    final messages = (snap['messages'] as List? ?? [])
        .whereType<Map>()
        .toList()
        .reversed
        .take(20)
        .toList();
    final block = snap['coordinatorBlock'] is Map
        ? Map<String, Object?>.from(snap['coordinatorBlock'] as Map)
        : null;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (block != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: .35),
                borderRadius: BorderRadius.circular(MobileSizes.radius),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${block['reason'] ?? state.tr('协调者已阻塞', 'Coordinator blocked')}',
                      style: MobileTheme.hintStyleOf(
                        context,
                        color: colors.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _retryCoordinator,
                    child: Text(state.tr('重试', 'Retry')),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Text(
                  state.tr('成员（${members.length}）', 'Members (${members.length})'),
                  style: MobileTheme.metaStyleOf(context),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: state.tr('刷新', 'Refresh'),
                onPressed: _load,
                icon: const LucideIcon('refresh-cw', size: 16),
              ),
            ],
          ),
          for (final m in members) ...[
            () {
              final name = '${m['name'] ?? ''}';
              final status = '${m['status'] ?? ''}';
              final model = '${m['model'] ?? ''}'.trim();
              final activity = '${m['currentActivity'] ?? ''}'.trim();
              final sid = m['sessionId'] as String?;
              final running = status == 'running' || status == 'working';
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _statusColor(context, status),
                    shape: BoxShape.circle,
                  ),
                ),
                title: Text(
                  name.isEmpty ? state.tr('未命名成员', 'Member') : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (model.isNotEmpty) model,
                    if (activity.isNotEmpty) activity,
                    if (status.isNotEmpty && activity.isEmpty) status,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MobileTheme.metaStyleOf(context),
                ),
                trailing: running
                    ? IconButton(
                        tooltip: state.tr('停止', 'Stop'),
                        icon: const LucideIcon('square', size: 16),
                        onPressed: () => _stopMember(name),
                      )
                    : sid != null && sid.isNotEmpty
                    ? LucideIcon(
                        'chevron-right',
                        size: 16,
                        color: colors.onSurfaceVariant,
                      )
                    : null,
                onTap: sid == null || sid.isEmpty
                    ? null
                    : () {
                        state.haptic('selection');
                        Navigator.pop(context);
                        openConversation(
                          context,
                          state,
                          desktopId: widget.desktopId,
                          sessionId: sid,
                        );
                      },
              );
            }(),
          ],
          if (messages.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              state.tr('公告板动态', 'Board feed'),
              style: MobileTheme.metaStyleOf(context),
            ),
            const SizedBox(height: 6),
            for (final msg in messages)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${msg['from'] ?? ''}',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${msg['text'] ?? ''}',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: MobileTheme.hintStyleOf(context),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
