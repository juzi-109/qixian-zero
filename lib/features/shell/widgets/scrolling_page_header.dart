import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// Keeps the list viewport stable while its title scrolls behind floating controls.
class ScrollingPageHeader extends StatefulWidget {
  const ScrollingPageHeader({
    super.key,
    required this.child,
    required this.headerBuilder,
    required this.topInset,
    this.maxScrollDepth = 0,
  });

  final Widget child;
  final Widget Function(BuildContext context, double scrollOffset)
  headerBuilder;
  final double topInset;
  final int maxScrollDepth;

  @override
  State<ScrollingPageHeader> createState() => _ScrollingPageHeaderState();
}

class _ScrollingPageHeaderState extends State<ScrollingPageHeader> {
  final _offset = ValueNotifier<double>(0);

  void _updateOffset(ScrollMetrics metrics, int depth) {
    if (depth > widget.maxScrollDepth || metrics.axis != Axis.vertical) return;
    final next = (metrics.pixels - metrics.minScrollExtent).clamp(
      0.0,
      double.infinity,
    );
    if (_offset.value != next) _offset.value = next;
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        _updateOffset(notification.metrics, notification.depth);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          _updateOffset(notification.metrics, notification.depth);
          return false;
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ScrollHeaderInset(extent: widget.topInset, child: widget.child),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, _) =>
                    widget.headerBuilder(context, offset),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ScrollHeaderInset extends InheritedWidget {
  const ScrollHeaderInset({
    super.key,
    required this.extent,
    required super.child,
  });

  final double extent;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScrollHeaderInset>()?.extent ??
      0;

  @override
  bool updateShouldNotify(ScrollHeaderInset oldWidget) =>
      extent != oldWidget.extent;
}

class ScrollHeaderSpacer extends StatelessWidget {
  const ScrollHeaderSpacer({super.key});

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: ScrollHeaderInset.of(context));
}

class FloatingHeaderSurface extends StatelessWidget {
  const FloatingHeaderSurface({
    super.key,
    required this.child,
    this.onImage = false,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final bool onImage;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = prism.LiquidGlassScope.of(context);
    final prismScheme = prism.Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final style = prism.LiquidGlassStyle.pill(prismScheme);
    final fill = onImage
        ? Colors.black.withValues(alpha: 0.20)
        : glass
        ? style.tint
        : scheme.surfaceContainerLow.withValues(alpha: 0.86);
    final rim = glass
        ? Colors.white.withValues(alpha: dark ? 0.22 : (onImage ? 0.24 : 0.55))
        : onImage
        ? Colors.white.withValues(alpha: 0.22)
        : scheme.outlineVariant.withValues(alpha: 0.28);
    final shape = prism.AppShape.full.copyWith(
      side: BorderSide(color: rim, width: glass ? 1.1 : 1),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: glass
            ? prism.menuShadows(prismScheme, 0.55)
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: onImage ? 0.10 : 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: prism.AppShape.full),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: glass ? (onImage ? 12 : style.hazeBlur) : 12,
            sigmaY: glass ? (onImage ? 12 : style.hazeBlur) : 12,
          ),
          child: Material(
            color: fill,
            shape: shape,
            clipBehavior: Clip.none,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}
