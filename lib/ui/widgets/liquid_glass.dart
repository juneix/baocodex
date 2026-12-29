import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// 轻量液态玻璃容器：基于原生 BackdropFilter 与高光描边，无额外着色器依赖。
class LiquidGlassSurface extends StatelessWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.blurSigma = 16,
    this.darkTint,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;

  /// 强制使用深色或浅色玻璃底；为空时跟随当前主题。
  final bool? darkTint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = darkTint ?? (Theme.of(context).brightness == Brightness.dark);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .28 : .07),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [
                        (darkTint == true
                                ? const Color(0xFF3A3A3C)
                                : scheme.surfaceContainerHigh)
                            .withValues(alpha: darkTint == true ? .78 : .68),
                        (darkTint == true
                                ? const Color(0xFF1F1F21)
                                : scheme.surfaceContainer)
                            .withValues(alpha: darkTint == true ? .72 : .46),
                      ]
                    : [
                        Colors.white.withValues(alpha: .82),
                        scheme.surfaceContainerLowest.withValues(alpha: .58),
                      ],
              ),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: .18)
                    : Colors.white.withValues(alpha: .88),
                width: .8,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
