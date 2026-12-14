import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The route barrier behind a dialog, menu or sheet.
///
/// Unlike Flutter's [ModalBarrier], any press on the blank area dismisses the
/// route at once — tapping, dragging, swiping or a stylus/wheel press all
/// count — so closing never requires a precise tap on the scrim. The route's
/// own content sits above the barrier and keeps receiving its own presses.
class PressDismissBarrier extends StatelessWidget {
  const PressDismissBarrier({
    super.key,
    required this.onDismiss,
    this.dismissible = true,
    this.semanticsLabel,
    this.barrierSemanticsDismissible,
    this.color,
    this.animation,
  });

  /// Called on the first press on the barrier when [dismissible] is true.
  final VoidCallback onDismiss;

  final bool dismissible;
  final String? semanticsLabel;
  final bool? barrierSemanticsDismissible;

  /// Fill color, faded in by [animation] when given.
  final Color? color;
  final Animation<double>? animation;

  @override
  Widget build(BuildContext context) {
    final platformSupportsDismiss =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
    final semanticsDismissible = dismissible && platformSupportsDismiss;
    final modalSemanticsDismissible =
        barrierSemanticsDismissible ?? semanticsDismissible;
    final excluding = !semanticsDismissible || !modalSemanticsDismissible;
    final dismissableSemantics = semanticsDismissible && semanticsLabel != null;

    final baseColor = color;
    Widget fill;
    if (baseColor == null) {
      fill = const SizedBox.expand();
    } else if (animation != null) {
      final animation = this.animation!;
      fill = AnimatedBuilder(
        animation: animation,
        builder: (_, _) => ColoredBox(
          color: baseColor.withValues(alpha: baseColor.a * animation.value),
        ),
      );
    } else {
      fill = ColoredBox(color: baseColor);
    }

    final barrier = Semantics(
      onTap: dismissableSemantics ? onDismiss : null,
      onDismiss: dismissableSemantics ? onDismiss : null,
      label: semanticsDismissible ? semanticsLabel : null,
      textDirection: dismissableSemantics ? Directionality.of(context) : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        child: ConstrainedBox(
          constraints: const BoxConstraints.expand(),
          child: fill,
        ),
      ),
    );

    return BlockSemantics(
      child: ExcludeSemantics(
        excluding: excluding,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: dismissible ? (_) => onDismiss() : null,
          onPointerPanZoomStart: dismissible ? (_) => onDismiss() : null,
          onPointerSignal: dismissible ? (_) => onDismiss() : null,
          child: barrier,
        ),
      ),
    );
  }
}
