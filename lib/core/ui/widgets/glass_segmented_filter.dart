import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../theme/app_motion.dart';

/// One segmented glass filter bar, shared by the search source filter and the
/// discovery platform selector so both pages show the same pill, sliding
/// indicator and press feel.
class GlassSegmentedFilter<T> extends StatelessWidget {
  const GlassSegmentedFilter({
    super.key,
    required this.filterKey,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.indicatorKey,
    this.itemKeyOf,
    this.semanticLabelOf,
    this.liveGlass = true,
  });

  final Key filterKey;
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final Key? indicatorKey;
  final Key Function(T value)? itemKeyOf;
  final String Function(T value)? semanticLabelOf;

  /// Build a live Liquid Glass pane. Discovery keeps this off so scrolling its
  /// cards never re-captures a backdrop each frame; the static rim and tint
  /// still match the glass surface.
  final bool liveGlass;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final prismScheme = prism.Theme.of(context).colorScheme;
    final selectedIndex = segments.indexWhere((segment) => segment.$1 == selected);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : AppMotion.medium;

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth / segments.length;
        return Stack(
          children: [
            AnimatedPositioned(
              key: indicatorKey,
              left: (selectedIndex < 0 ? 0 : selectedIndex) * itemWidth,
              top: 0,
              bottom: 0,
              width: itemWidth,
              duration: duration,
              curve: AppMotion.emphasized,
              child: const _SlidingIndicator(),
            ),
            Row(
              children: [
                for (final (value, label) in segments)
                  Expanded(
                    child: _SegmentItem(
                      key: itemKeyOf?.call(value),
                      label: label,
                      selected: value == selected,
                      semanticLabel: semanticLabelOf?.call(value),
                      onTap: () => onSelected(value),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );

    final glass = prism.LiquidGlassScope.of(context);
    final dark = scheme.brightness == Brightness.dark;
    final staticGlassStyle = prism.LiquidGlassStyle.pill(prismScheme);
    final surface = glass && liveGlass
        ? ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: prism.LiquidGlass(
              borderRadius: BorderRadius.circular(16),
              style: staticGlassStyle,
              child: content,
            ),
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: glass
                  ? Color.alphaBlend(
                      scheme.surfaceContainerHigh.withValues(
                        alpha: dark ? 0.28 : 0.18,
                      ),
                      staticGlassStyle.tint,
                    )
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: glass
                    ? Colors.white.withValues(alpha: dark ? 0.24 : 0.55)
                    : scheme.outlineVariant.withValues(alpha: 0.28),
                width: glass ? 1.1 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: scheme.shadow.withValues(alpha: 0.07),
                  blurRadius: 16,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: content,
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SizedBox(
        key: filterKey,
        height: 42,
        child: Padding(padding: const EdgeInsets.all(3), child: surface),
      ),
    );
  }
}

class _SlidingIndicator extends StatelessWidget {
  const _SlidingIndicator();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.secondaryContainer.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.10)),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.10),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentItem extends StatefulWidget {
  const _SegmentItem({
    super.key,
    required this.label,
    required this.selected,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  State<_SegmentItem> createState() => _SegmentItemState();
}

class _SegmentItemState extends State<_SegmentItem> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.medium;
    final foreground = widget.selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return SizedBox.expand(
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.semanticLabel,
        excludeSemantics: widget.semanticLabel != null,
        child: prism.ElasticPress(
          child: prism.PressSurface(
            fill: Colors.transparent,
            shape: prism.AppShape.all(13),
            look: prism.PressLook.tint,
            foreground: foreground,
            inkColor: foreground,
            onPressed: widget.onTap,
            padding: EdgeInsets.zero,
            childFills: true,
            child: AnimatedDefaultTextStyle(
              duration: duration,
              curve: AppMotion.emphasized,
              style: TextStyle(
                color: foreground,
                fontSize: 12.5,
                fontWeight: widget.selected
                    ? FontWeight.w600
                    : FontWeight.w500,
                height: 1,
                letterSpacing: 0,
              ),
              child: Center(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
