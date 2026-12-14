import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// The app's floating action pill: Prism glass when Liquid Glass is on, and a
/// Prism-shaped tonal pill when it is off. Used by every floating action so
/// discovery, search paging and "locate current" share one shape, one press
/// feel and one tint.
class AppGlassPillButton extends StatelessWidget {
  const AppGlassPillButton({
    super.key,
    this.icon,
    this.label,
    this.tooltip,
    this.onPressed,
    this.accent = false,
    this.minWidth = 0,
    this.height = 48,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.liveGlass = true,
  });

  final Widget? icon;
  final Widget? label;
  final String? tooltip;
  final VoidCallback? onPressed;

  /// A primary-tinted pane instead of the neutral glass pill.
  final bool accent;

  final double minWidth;
  final double height;
  final EdgeInsets padding;

  /// Keep the live glass pane off for controls that stay on screen over a
  /// long scroll (discovery cards), where a static glass surface avoids
  /// capturing the backdrop every frame.
  final bool liveGlass;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final prismScheme = prism.Theme.of(context).colorScheme;
    final glass = prism.LiquidGlassScope.of(context);
    final enabled = onPressed != null;
    final dark = scheme.brightness == Brightness.dark;
    final foreground = accent ? scheme.onPrimary : scheme.onSurface;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) IconTheme.merge(data: IconThemeData(size: 22, color: foreground), child: icon!),
        if (icon != null && label != null) const SizedBox(width: 8),
        ?label,
      ],
    );
    Widget surface = prism.PressSurface(
      fill: glass
          ? Colors.transparent
          : accent
          ? scheme.primary
          : scheme.surfaceContainerHigh,
      shape: prism.AppShape.full,
      look: prism.PressLook.tint,
      side: glass
          ? BorderSide.none
          : BorderSide(
              color: accent
                  ? scheme.primary.withValues(alpha: 0.35)
                  : scheme.outlineVariant.withValues(alpha: 0.42),
            ),
      foreground: foreground,
      inkColor: foreground,
      textStyle: TextStyle(
        color: foreground,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.1,
      ),
      padding: padding,
      minimum: BoxConstraints(minWidth: minWidth, minHeight: height),
      onPressed: onPressed,
      childFills: true,
      child: content,
    );
    final style = accent
        ? prism.LiquidGlassStyle.tinted(prismScheme, prismScheme.primary)
        : prism.LiquidGlassStyle.pill(prismScheme);
    if (glass && liveGlass) {
      surface = prism.ElasticPress(
        enabled: enabled,
        child: prism.LiquidGlass(
          style: style,
          borderRadius: BorderRadius.circular(999),
          shadows: prism.menuShadows(prismScheme, 0.75),
          child: surface,
        ),
      );
    } else if (glass) {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            (accent ? scheme.primary : scheme.surfaceContainerHigh).withValues(
              alpha: dark ? 0.34 : 0.20,
            ),
            style.tint,
          ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.24 : 0.55),
            width: 1.1,
          ),
          boxShadow: prism.menuShadows(prismScheme, 0.75),
        ),
        child: surface,
      );
    } else {
      surface = DecoratedBox(
        decoration: ShapeDecoration(
          shape: prism.AppShape.full,
          shadows: [
            BoxShadow(
              color: scheme.shadow.withValues(
                alpha: scheme.brightness == Brightness.dark ? 0.24 : 0.12,
              ),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: surface,
      );
    }
    final sized = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height, minWidth: minWidth),
      child: surface,
    );
    final tooltip = this.tooltip;
    return tooltip == null
        ? sized
        : Tooltip(message: tooltip, child: sized);
  }
}
