import 'package:flutter/widgets.dart';
import 'package:prism_ui/drag_back.dart';

typedef DragFollowTransitionBuilder =
    Widget Function(
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    );

/// Custom transition page whose route also lets a horizontal back drag steer
/// the transition animation with the finger, matching Prism's card pages.
class DragFollowPage<T> extends Page<T> {
  const DragFollowPage({
    super.key,
    required this.builder,
    required this.transitionBuilder,
    required this.transitionDuration,
    required this.reverseTransitionDuration,
    this.slideOnDrag = true,
  });

  final WidgetBuilder builder;
  final DragFollowTransitionBuilder transitionBuilder;
  final Duration transitionDuration;
  final Duration reverseTransitionDuration;

  /// Whether the drag also slides the page; the zoom transition already moves
  /// itself through the route animation.
  final bool slideOnDrag;

  @override
  Route<T> createRoute(BuildContext context) => _DragFollowRoute<T>(this);
}

class _DragFollowRoute<T> extends PageRoute<T> with DragBackRouteMixin<T> {
  _DragFollowRoute(this.page) : super(settings: page);

  final DragFollowPage<T> page;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => page.transitionDuration;

  @override
  Duration get reverseTransitionDuration => page.reverseTransitionDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: page.builder(context),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final transition = page.transitionBuilder(
      context,
      animation,
      secondaryAnimation,
      child,
    );
    final followed = page.slideOnDrag
        ? dragBackSlide(context, animation, transition)
        : transition;
    return dragBackDetector(followed);
  }
}
