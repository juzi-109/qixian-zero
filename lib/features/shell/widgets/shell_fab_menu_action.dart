import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class ShellFabMenuAction extends StatelessWidget {
  const ShellFabMenuAction({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final prismScheme = prism.Theme.of(context).colorScheme;
    final active = enabled || selected;
    final foreground = active
        ? prismScheme.onSecondaryContainer
        : prismScheme.onSurfaceVariant.withValues(alpha: 0.38);
    final glass = prism.LiquidGlassScope.of(context);
    final surface = prism.PressSurface(
      fill: glass
          ? Colors.transparent
          : active
          ? prismScheme.secondaryContainer
          : prismScheme.surfaceContainerHigh,
      shape: prism.AppShape.full,
      look: prism.PressLook.tint,
      foreground: foreground,
      inkColor: foreground,
      side: glass
          ? BorderSide.none
          : BorderSide(
              color: active
                  ? scheme.outlineVariant.withValues(alpha: 0.24)
                  : scheme.outlineVariant.withValues(alpha: 0.34),
            ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      minimum: const BoxConstraints(minHeight: 48, minWidth: 124),
      onPressed: enabled ? onPressed : null,
      childFills: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ],
      ),
    );
    if (!glass) {
      return DecoratedBox(
        decoration: ShapeDecoration(
          shape: prism.AppShape.full,
          shadows: [
            BoxShadow(
              color: scheme.shadow.withValues(
                alpha: scheme.brightness == Brightness.dark ? 0.24 : 0.14,
              ),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: surface,
      );
    }
    final style = active
        ? prism.LiquidGlassStyle.tinted(
            prismScheme,
            prismScheme.secondaryContainer,
          )
        : prism.LiquidGlassStyle.pill(prismScheme);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: prism.LiquidGlass(
        borderRadius: BorderRadius.circular(999),
        style: style,
        shadows: prism.menuShadows(prismScheme, 0.65),
        child: surface,
      ),
    );
  }
}
