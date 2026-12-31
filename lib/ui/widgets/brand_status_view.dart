import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../theme/app_theme.dart';
import 'lucide_icon.dart';

/// 品牌态空状态：光学居中（偏上约 40%–45%），连接中呼吸浮动 + 柔光晕，
/// 离线/失败时温和降饱和（75% 灰化 + 55% 不透明度，不变成纯黑）。
class BrandStatusView extends StatefulWidget {
  const BrandStatusView({
    super.key,
    required this.title,
    this.subtitle,
    this.logoSize = 80,
    this.connecting = false,
    this.retryLabel,
    this.onRetry,
  });

  final String title;
  final String? subtitle;
  final double logoSize;
  final bool connecting;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  State<BrandStatusView> createState() => _BrandStatusViewState();
}

class _BrandStatusViewState extends State<BrandStatusView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  // 75% 灰化矩阵：柔和浅灰，不会压成死黑。
  static const _mutedMatrix = ColorFilter.matrix(<double>[
    0.4094, 0.5364, 0.0542, 0, 0,
    0.1594, 0.7864, 0.0542, 0, 0,
    0.1594, 0.5364, 0.3042, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(BrandStatusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connecting != widget.connecting) _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.connecting) {
      _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final logoSize = widget.logoSize;
    final radius = BorderRadius.circular((logoSize * 0.225).roundToDouble());
    final rawLogo = ClipRRect(
      borderRadius: radius,
      child: SvgPicture.asset(
        'assets/icons/baocodex.svg',
        width: logoSize,
        height: logoSize,
      ),
    );
    return Align(
      alignment: const Alignment(0, -0.18),
      child: Padding(
        padding: const EdgeInsets.all(MobileSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: logoSize + 16,
              child: widget.connecting
                  ? AnimatedBuilder(
                      animation: _controller,
                      builder: (_, child) {
                        final t = Curves.easeInOut.transform(_controller.value);
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            Transform.scale(
                              scale: 0.9 + 0.28 * t,
                              child: Opacity(
                                opacity: 0.45 + 0.45 * t,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      logoSize * 0.35,
                                    ),
                                    gradient: RadialGradient(
                                      colors: [
                                        colors.primary.withValues(alpha: .28),
                                        colors.primary.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                  child: SizedBox.square(
                                    dimension: logoSize + 16,
                                  ),
                                ),
                              ),
                            ),
                            Transform.translate(
                              offset: Offset(0, -4 * t),
                              child: Transform.scale(
                                scale: 1 - 0.05 * t,
                                child: Opacity(
                                  opacity: 1 - 0.18 * t,
                                  child: child,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                      child: rawLogo,
                    )
                  : Center(
                      child: Opacity(
                        opacity: 0.55,
                        child: ColorFiltered(
                          colorFilter: _mutedMatrix,
                          child: rawLogo,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: MobileSpace.md),
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 8),
            // 固定高度的第二行槽位：连接中放辅助文字，失败时原位替换为「重试」按钮，避免整体上下跳动。
            SizedBox(
              height: 40,
              child: Center(
                child:
                    !widget.connecting &&
                        widget.onRetry != null &&
                        widget.retryLabel != null
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 6,
                          ),
                        ),
                        onPressed: widget.onRetry,
                        icon: const LucideIcon('refresh-cw', size: 16),
                        label: Text(widget.retryLabel!),
                      )
                    : switch (widget.subtitle) {
                        final sub? when sub.isNotEmpty => Text(
                          sub,
                          textAlign: TextAlign.center,
                          style: MobileTheme.hintStyleOf(context),
                        ),
                        _ => const SizedBox.shrink(),
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
