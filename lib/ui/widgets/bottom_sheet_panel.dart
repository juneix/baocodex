import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'liquid_glass.dart';
import 'lucide_icon.dart';

/// 从下呼出的弹层高度只有三档，避免每个弹层各高各的。
enum SheetSize {
  small(.46),
  medium(.66),
  large(.9);

  const SheetSize(this.fraction);

  final double fraction;
}

/// 从下呼出的弹层统一的外框：左右下留安全距离、圆角、按档位限高；
/// [expandable] 为 true 时顶部显示拖拽指示条，支持从 66% 上拉展开到 92%。
Future<T?> showBottomSheetSurface<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  SheetSize size = SheetSize.medium,
  bool requestFocus = false,
  bool expandable = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  requestFocus: requestFocus,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black.withValues(alpha: .18),
  elevation: 0,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (context) => LayoutBuilder(
    builder: (context, constraints) {
      final insets = MediaQuery.viewInsetsOf(context).bottom;
      final safe = MediaQuery.paddingOf(context).bottom;
      final available = (constraints.maxHeight - insets - safe - 8).clamp(
        0.0,
        double.infinity,
      );
      Widget wrapGlass(Widget child) => LiquidGlassSurface(
        borderRadius: BorderRadius.circular(24),
        blurSigma: 18,
        child: Material(
          color: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
      if (expandable) {
        return Padding(
          padding: EdgeInsets.only(bottom: insets),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: available),
              child: _ExpandableSheetSurface(
                available: available,
                wrapGlass: wrapGlass,
                builder: builder,
              ),
            ),
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.only(bottom: insets),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: available * size.fraction),
            child: wrapGlass(builder(context)),
          ),
        ),
      );
    },
  ),
);

/// 可上拉展开的液态玻璃底部弹层：顶部拖拽条与标题栏上缘可直接拖动，
/// 在 66% 与 92% 两档之间吸附，继续下拉过 45% 时关闭。
class _ExpandableSheetSurface extends StatefulWidget {
  const _ExpandableSheetSurface({
    required this.available,
    required this.wrapGlass,
    required this.builder,
  });

  final double available;
  final Widget Function(Widget child) wrapGlass;
  final WidgetBuilder builder;

  @override
  State<_ExpandableSheetSurface> createState() =>
      _ExpandableSheetSurfaceState();
}

class _ExpandableSheetSurfaceState extends State<_ExpandableSheetSurface> {
  static const _initial = 0.66;
  static const _expanded = 0.92;
  static const _min = 0.42;

  late double _fraction = _initial;
  bool _dragging = false;

  void _onDragUpdate(DragUpdateDetails details) {
    if (widget.available <= 0) return;
    final delta = -details.delta.dy / widget.available;
    setState(() {
      _dragging = true;
      _fraction = (_fraction + delta).clamp(0.2, _expanded);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    setState(() => _dragging = false);
    if (velocity > 650 || _fraction < _min) {
      Navigator.pop(context);
      return;
    }
    final double target;
    if (velocity < -450) {
      target = _expanded;
    } else if (velocity > 250) {
      target = _initial;
    } else {
      target = (_fraction - _initial).abs() < (_fraction - _expanded).abs()
          ? _initial
          : _expanded;
    }
    setState(() => _fraction = target);
  }

  @override
  Widget build(BuildContext context) {
    final height = (widget.available * _fraction).clamp(0.0, widget.available);
    return AnimatedContainer(
      duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      height: height,
      child: widget.wrapGlass(
        Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: _onDragUpdate,
              onVerticalDragEnd: _onDragEnd,
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant
                            .withValues(alpha: .35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
            Expanded(child: widget.builder(context)),
          ],
        ),
      ),
    );
  }
}

/// 底部浮层共用固定标题、关闭按钮与安全区，长内容由调用方滚动。
Future<T?> showBottomSheetPanel<T>(
  BuildContext context, {
  required String title,
  required String closeLabel,
  required WidgetBuilder builder,
  List<Widget> actions = const [],
  SheetSize size = SheetSize.medium,
  bool expandable = false,
}) => showBottomSheetSurface<T>(
  context,
  size: size,
  expandable: expandable,
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          MobileSpace.lg,
          MobileSpace.sm,
          MobileSpace.sm,
          MobileSpace.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            ...actions,
            IconButton(
              tooltip: closeLabel,
              onPressed: () => Navigator.pop(context),
              icon: const LucideIcon('x', size: 22),
            ),
          ],
        ),
      ),
      Flexible(child: builder(context)),
    ],
  ),
);
