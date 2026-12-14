import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// A Prism glass dialog frame for dialogs whose content is richer than an
/// alert: it follows the alert's corner, glass, rim and shadow when Liquid
/// Glass is on, and the floating surface when it is off.
class AppGlassDialogSurface extends StatelessWidget {
  const AppGlassDialogSurface({
    super.key,
    required this.child,
    this.maxWidth = 460,
    this.maxHeight,
    this.inset = const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
  });

  final Widget child;
  final double maxWidth;
  final double? maxHeight;
  final EdgeInsets inset;

  @override
  Widget build(BuildContext context) {
    final prismScheme = prism.Theme.of(context).colorScheme;
    final glass = prism.LiquidGlassScope.of(context);
    Widget buildSurface(double width) {
      final content = SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxHeight ?? double.infinity,
          ),
          child: child,
        ),
      );
      if (glass) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(prism.AppCorner.alert),
          child: prism.LiquidGlass(
            style: prism.LiquidGlassStyle.alert(prismScheme),
            borderRadius: BorderRadius.circular(prism.AppCorner.alert),
            shadows: prism.menuShadows(prismScheme),
            child: content,
          ),
        );
      }
      final fill = prism.SurfaceLevel.floatingOf(prismScheme).colorOf(
        prismScheme,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(prism.AppCorner.alert),
          border: Border.all(
            color: prismScheme.outlineVariant.withValues(alpha: 0.25),
          ),
          boxShadow: prism.menuShadows(prismScheme),
        ),
        child: content,
      );
    }

    return Padding(
      padding: MediaQuery.viewInsetsOf(context) + inset,
      child: MediaQuery.removeViewInsets(
        removeLeft: true,
        removeTop: true,
        removeRight: true,
        removeBottom: true,
        context: context,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => Center(
              child: buildSurface(math.min(maxWidth, constraints.maxWidth)),
            ),
          ),
        ),
      ),
    );
  }
}
