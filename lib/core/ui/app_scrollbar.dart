import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Reports whether a global pointer position lands on the interactive thumb of
/// an [AppScrollbar].
typedef ScrollbarThumbHitTester =
    bool Function(Offset position, PointerDeviceKind kind);

final Set<ScrollbarThumbHitTester> _thumbHitTesters = {};

/// True while [position] is on a draggable scrollbar thumb. Edge swipe
/// recognizers use this to yield to scrollbar dragging instead of fighting it.
bool isPointerOverAppScrollbarThumb(Offset position, PointerDeviceKind kind) {
  for (final tester in _thumbHitTesters) {
    if (tester(position, kind)) return true;
  }
  return false;
}

class AppScrollbar extends StatefulWidget {
  const AppScrollbar({
    super.key,
    required this.controller,
    required this.child,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends State<AppScrollbar>
    with SingleTickerProviderStateMixin {
  static const double _thickness = 8;
  static const double _crossAxisMargin = 8;
  // Fixed thumb length so the bar reads the same regardless of how much the
  // page overflows, and stays long enough to grab comfortably.
  static const double _thumbLength = 56;
  static const double _minThumbLength = 32;
  static const double _interactiveRadius = 24;
  static const Duration _fadeDuration = Duration(milliseconds: 300);
  static const Duration _timeToFade = Duration(milliseconds: 600);

  late final AnimationController _fadeController = AnimationController(
    vsync: this,
    duration: _fadeDuration,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _fadeController,
    curve: Curves.fastOutSlowIn,
  );
  final ValueNotifier<int> _repaintTick = ValueNotifier<int>(0);
  final GlobalKey _paintKey = GlobalKey();
  late final ScrollbarThumbHitTester _thumbHitTester = _isPointerOverThumb;

  Timer? _fadeTimer;
  ScrollMetrics? _metrics;
  EdgeInsets _mediaPadding = EdgeInsets.zero;
  bool _isRtl = false;
  Color _thumbColor = Colors.black;

  bool _dragging = false;
  Drag? _thumbDrag;
  ScrollHoldController? _thumbHold;
  ScrollPosition? _dragPosition;
  double? _dragStartThumbOffset;
  double? _dragStartTravel;
  double? _dragStartLocalY;
  bool _dragReversed = false;

  @override
  void initState() {
    super.initState();
    _thumbHitTesters.add(_thumbHitTester);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mediaPadding = MediaQuery.paddingOf(context);
    _isRtl = Directionality.of(context) == TextDirection.rtl;
    _thumbColor = Theme.of(context).colorScheme.primary;
  }

  @override
  void didUpdateWidget(covariant AppScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _metrics = null;
      _cancelThumbDrag();
      _repaintTick.value++;
    }
  }

  @override
  void dispose() {
    _thumbHitTesters.remove(_thumbHitTester);
    _fadeTimer?.cancel();
    _cancelThumbDrag();
    _fadeController.dispose();
    _repaintTick.dispose();
    super.dispose();
  }

  RenderBox? get _paintBox {
    final renderObject = _paintKey.currentContext?.findRenderObject();
    return renderObject is RenderBox && renderObject.hasSize
        ? renderObject
        : null;
  }

  ScrollPosition? get _position {
    final controller = widget.controller;
    if (!controller.hasClients || controller.positions.length != 1) {
      return null;
    }
    return controller.position;
  }

  bool get _isPageVisible {
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    var visible = true;
    context.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) {
        visible = false;
        return false;
      }
      if (widget is TickerMode && !widget.enabled) {
        visible = false;
        return false;
      }
      return true;
    });
    return visible;
  }

  void _updateMetrics(ScrollMetrics metrics) {
    final previous = _metrics;
    if (previous != null &&
        previous.pixels == metrics.pixels &&
        previous.minScrollExtent == metrics.minScrollExtent &&
        previous.maxScrollExtent == metrics.maxScrollExtent &&
        previous.viewportDimension == metrics.viewportDimension &&
        previous.axisDirection == metrics.axisDirection) {
      return;
    }
    _metrics = metrics;
    _repaintTick.value++;
  }

  _ThumbGeometry? _geometryFor(Size size) {
    final metrics = _metrics;
    if (metrics == null) return null;
    final axisDirection = metrics.axisDirection;
    if (axisDirection != AxisDirection.down &&
        axisDirection != AxisDirection.up) {
      return null;
    }
    final scrollableExtent = metrics.maxScrollExtent - metrics.minScrollExtent;
    if (scrollableExtent <= 0) return null;

    final viewport = metrics.viewportDimension;
    final trackTop = _mediaPadding.top;
    final trackExtent = viewport - _mediaPadding.vertical;
    if (trackExtent <= 0) return null;

    final lower = math.min(_minThumbLength, trackExtent);
    final upper = math.max(lower, trackExtent);
    final thumbExtent = _thumbLength.clamp(lower, upper).toDouble();
    final traversable = trackExtent - thumbExtent;

    final reversed = axisDirection == AxisDirection.up;
    final fractionPast =
        ((metrics.pixels - metrics.minScrollExtent) / scrollableExtent)
            .clamp(0.0, 1.0)
            .toDouble();
    final past = reversed ? 1 - fractionPast : fractionPast;
    final thumbOffset = past * traversable;
    final left = _isRtl
        ? _crossAxisMargin + _mediaPadding.left
        : size.width - _thickness - _crossAxisMargin - _mediaPadding.right;

    return _ThumbGeometry(
      thumbRect: Rect.fromLTWH(
        left,
        trackTop + thumbOffset,
        _thickness,
        thumbExtent,
      ),
      thumbOffset: thumbOffset,
      traversable: traversable,
      reversed: reversed,
    );
  }

  bool _isPointerOverThumb(Offset position, PointerDeviceKind kind) {
    if (!mounted || !_isPageVisible) return false;
    if (_opacity.value == 0) return false;
    if (!_canDrag) return false;
    final renderBox = _paintBox;
    if (renderBox == null) return false;
    final geometry = _geometryFor(renderBox.size);
    if (geometry == null) return false;
    final local = renderBox.globalToLocal(position);
    final hitRect = geometry.thumbRect.expandToInclude(
      Rect.fromCircle(
        center: geometry.thumbRect.center,
        radius: _interactiveRadius,
      ),
    );
    return hitRect.contains(local);
  }

  bool get _canDrag {
    final position = _position;
    if (position == null) return false;
    return position.hasContentDimensions &&
        position.maxScrollExtent - position.minScrollExtent > 0;
  }

  bool _handleScrollMetrics(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    if (_position != null) _updateMetrics(notification.metrics);
    return false;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (_position != null) _updateMetrics(notification.metrics);
    final metrics = notification.metrics;
    if (metrics.maxScrollExtent <= metrics.minScrollExtent) {
      _fadeTimer?.cancel();
      if (_fadeController.isForwardOrCompleted) {
        _fadeController.reverse();
      }
      return false;
    }
    if (notification is ScrollUpdateNotification ||
        notification is OverscrollNotification) {
      if (!_fadeController.isForwardOrCompleted) {
        _fadeController.forward();
      }
      _fadeTimer?.cancel();
    } else if (notification is ScrollEndNotification) {
      if (_thumbDrag == null) _scheduleFadeOut();
    }
    return false;
  }

  void _scheduleFadeOut() {
    _fadeTimer?.cancel();
    _fadeTimer = Timer(_timeToFade, () {
      _fadeTimer = null;
      if (mounted && !_dragging) _fadeController.reverse();
    });
  }

  bool _hitTestPointer(PointerEvent event) {
    return _isPointerOverThumb(event.position, event.kind);
  }

  void _handleThumbDown(DragDownDetails details) {
    _fadeTimer?.cancel();
    if (!_fadeController.isForwardOrCompleted) _fadeController.forward();
    if (!_canDrag) return;
    final position = _position;
    if (position == null) return;
    _dragPosition = position;
    _thumbHold?.cancel();
    _thumbHold = position.hold(() {
      _thumbHold = null;
    });
  }

  void _releaseUnusedHold() {
    if (_thumbDrag == null && _thumbHold != null) {
      _thumbHold?.cancel();
      _thumbHold = null;
    }
  }

  void _handleThumbStart(DragStartDetails details) {
    final renderBox = _paintBox;
    final position = _dragPosition ?? _position;
    if (renderBox == null || position == null) return;
    final local = renderBox.globalToLocal(details.globalPosition);
    final geometry = _geometryFor(renderBox.size);
    if (geometry == null) return;
    _dragging = true;
    _fadeTimer?.cancel();
    _fadeController.forward();
    _repaintTick.value++;

    _dragStartThumbOffset = geometry.thumbOffset;
    _dragStartTravel = geometry.traversable;
    _dragStartLocalY = local.dy;
    _dragReversed = geometry.reversed;
    _thumbDrag = position.drag(
      DragStartDetails(
        globalPosition: details.globalPosition,
        localPosition: local,
        sourceTimeStamp: details.sourceTimeStamp,
        kind: details.kind,
      ),
      () {
        _thumbDrag = null;
      },
    );
  }

  void _handleThumbUpdate(DragUpdateDetails details) {
    final drag = _thumbDrag;
    final position = _dragPosition;
    final renderBox = _paintBox;
    final startOffset = _dragStartThumbOffset;
    final travel = _dragStartTravel;
    final startY = _dragStartLocalY;
    if (drag == null ||
        position == null ||
        renderBox == null ||
        startOffset == null ||
        travel == null ||
        startY == null) {
      return;
    }
    final local = renderBox.globalToLocal(details.globalPosition);
    final thumbDelta = _dragReversed ? startY - local.dy : local.dy - startY;
    if (travel <= 0) return;
    final nextOffset = (startOffset + thumbDelta).clamp(0.0, travel).toDouble();
    final fraction = nextOffset / travel;
    final scrollable = position.maxScrollExtent - position.minScrollExtent;
    if (scrollable <= 0) return;
    final target = _dragReversed
        ? position.maxScrollExtent - fraction * scrollable
        : position.minScrollExtent + fraction * scrollable;
    final clamped = target
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final current = position.pixels;
    final primaryDelta = _dragReversed ? clamped - current : current - clamped;
    if (primaryDelta == 0) return;
    drag.update(
      DragUpdateDetails(
        globalPosition: details.globalPosition,
        localPosition: local,
        sourceTimeStamp: details.sourceTimeStamp,
        delta: Offset(0, primaryDelta),
        primaryDelta: primaryDelta,
        kind: details.kind,
      ),
    );
  }

  void _handleThumbEnd(DragEndDetails details) {
    final renderBox = _paintBox;
    final local = renderBox?.globalToLocal(details.globalPosition);
    final platform = ScrollConfiguration.of(context).getPlatform(context);
    final adjustedVelocity =
        platform == TargetPlatform.iOS || platform == TargetPlatform.android
        ? -details.velocity
        : Velocity.zero;
    _thumbDrag?.end(
      DragEndDetails(
        globalPosition: details.globalPosition,
        localPosition: local,
        velocity: adjustedVelocity,
        primaryVelocity: adjustedVelocity.pixelsPerSecond.dy,
      ),
    );
    _thumbDrag = null;
    _resetDragState();
    _scheduleFadeOut();
  }

  void _handleThumbCancel() {
    _cancelThumbDrag();
    _resetDragState();
    if (mounted) _scheduleFadeOut();
  }

  void _cancelThumbDrag() {
    _thumbHold?.cancel();
    _thumbHold = null;
    _thumbDrag?.cancel();
    _thumbDrag = null;
    _resetDragState();
  }

  void _resetDragState() {
    if (_dragging) {
      _dragging = false;
      _repaintTick.value++;
    }
    _dragPosition = null;
    _dragStartThumbOffset = null;
    _dragStartTravel = null;
    _dragStartLocalY = null;
    _dragReversed = false;
  }

  Map<Type, GestureRecognizerFactory> get _gestures {
    return <Type, GestureRecognizerFactory>{
      _ThumbDragRecognizer:
          GestureRecognizerFactoryWithHandlers<_ThumbDragRecognizer>(
            () => _ThumbDragRecognizer(hitTest: _hitTestPointer),
            (instance) {
              instance
                ..hitTest = _hitTestPointer
                ..onDown = _handleThumbDown
                ..onStart = _handleThumbStart
                ..onUpdate = _handleThumbUpdate
                ..onEnd = _handleThumbEnd
                ..onCancel = _handleThumbCancel
                ..gestureSettings = const DeviceGestureSettings(touchSlop: 0)
                ..dragStartBehavior = DragStartBehavior.down;
            },
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _handleScrollMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerUp: (_) => _releaseUnusedHold(),
          onPointerCancel: (_) => _releaseUnusedHold(),
          child: RawGestureDetector(
            behavior: HitTestBehavior.translucent,
            gestures: _gestures,
            child: CustomPaint(
              key: _paintKey,
              foregroundPainter: _AppScrollbarPainter(this),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _ThumbGeometry {
  const _ThumbGeometry({
    required this.thumbRect,
    required this.thumbOffset,
    required this.traversable,
    required this.reversed,
  });

  final Rect thumbRect;
  final double thumbOffset;
  final double traversable;
  final bool reversed;
}

class _AppScrollbarPainter extends CustomPainter {
  _AppScrollbarPainter(this.state)
    : super(repaint: Listenable.merge([state._fadeController, state._repaintTick]));

  final _AppScrollbarState state;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = state._opacity.value;
    if (opacity <= 0) return;
    final geometry = state._geometryFor(size);
    if (geometry == null) return;
    final alpha = (state._dragging ? 0.96 : 0.72) * opacity;
    final paint = Paint()..color = state._thumbColor.withValues(alpha: alpha);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        geometry.thumbRect,
        const Radius.circular(_AppScrollbarState._thickness / 2),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _AppScrollbarPainter oldDelegate) => true;
}

class _ThumbDragRecognizer extends VerticalDragGestureRecognizer {
  _ThumbDragRecognizer({required this.hitTest});

  bool Function(PointerEvent event) hitTest;

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;

  @override
  bool isPointerAllowed(PointerEvent event) {
    return hitTest(event) && super.isPointerAllowed(event);
  }
}
