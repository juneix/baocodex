import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../chat/chat_models.dart';
import '../../chat/widgets/tool_call_row.dart'
    show
        TodoItem,
        todoItems,
        todoDoneIcon,
        todoDoingIcon,
        todoOpenIcon;
import '../../link/chat_codec.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/bottom_sheet_panel.dart';
import '../widgets/lucide_icon.dart';

/// 从当前会话消息流末尾往前找最新一条有效的 `ToolKind.todo` 列表。
List<TodoItem> latestTodos(Iterable<Object?> items) {
  final list = items is List<Object?> ? items : items.toList();
  for (var i = list.length - 1; i >= 0; i--) {
    final decoded = ChatCodec.decode(list[i]);
    if (decoded is! ToolCallItem ||
        decoded.kind != ToolKind.todo ||
        decoded.status == ToolStatus.failed) {
      continue;
    }
    final todos = todoItems(decoded.tool, decoded.input, decoded.output);
    if (todos != null && todos.isNotEmpty) return todos;
  }
  return const [];
}

/// 输入框上方的紧凑待办进度条，点击弹出底部玻璃弹窗查看完整列表。
class TodoProgressBar extends StatelessWidget {
  const TodoProgressBar({
    super.key,
    required this.state,
    required this.todos,
  });

  final AppState state;
  final List<TodoItem> todos;

  @override
  Widget build(BuildContext context) {
    if (todos.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final done = todos.where((t) => t.status == 'completed').length;
    final total = todos.length;
    final active =
        todos.where((t) => t.status == 'in_progress').firstOrNull ??
        todos.where((t) => t.status != 'completed').firstOrNull ??
        todos.last;
    final allDone = done == total;
    final progress = total == 0 ? 0.0 : done / total;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('todo-progress-bar'),
          onTap: () => _showTodoSheet(context, done, total),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outlineVariant, width: .5),
            ),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 22,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 2,
                        backgroundColor: colors.outlineVariant,
                        color: allDone
                            ? const Color(0xFF3FB950)
                            : colors.primary,
                      ),
                      Text(
                        '$total',
                        style: TextStyle(
                          fontSize: MobileType.caption,
                          height: 1,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  state.tr('待办 $done/$total', 'Todos $done/$total'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: allDone ? const Color(0xFF3FB950) : colors.onSurface,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    allDone
                        ? state.tr('全部完成', 'All done')
                        : active.content,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MobileTheme.metaStyleOf(context),
                  ),
                ),
                const SizedBox(width: 4),
                LucideIcon(
                  'chevron-right',
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTodoSheet(BuildContext context, int done, int total) =>
      showBottomSheetPanel<void>(
        context,
        title: state.tr('待办 $done/$total', 'Todos $done/$total'),
        closeLabel: state.tr('关闭', 'Close'),
        size: SheetSize.medium,
        builder: (sheetContext) {
          final scheme = Theme.of(sheetContext).colorScheme;
          final dark = Theme.of(sheetContext).brightness == Brightness.dark;
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: todos.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, index) {
              final todo = todos[index];
              final isDone = todo.status == 'completed';
              final isActive = todo.status == 'in_progress';
              final (icon, color) = switch (todo.status) {
                'completed' => (
                  todoDoneIcon,
                  dark ? const Color(0xFF2EA043) : const Color(0xFF3FB950),
                ),
                'in_progress' => (
                  todoDoingIcon,
                  dark ? const Color(0xFF58A6FF) : const Color(0xFF4493F8),
                ),
                _ => (todoOpenIcon, scheme.onSurfaceVariant),
              };
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: SvgPicture.asset(
                      icon,
                      width: 16,
                      height: 16,
                      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      todo.content,
                      style: Theme.of(sheetContext).textTheme.bodyMedium
                          ?.copyWith(
                            fontWeight: isActive ? FontWeight.w600 : null,
                            color: isDone
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      );
}
