import 'dart:async';
import 'package:flutter/physics.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/prism_glyphs.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../router.dart';
import '../player/player_controller.dart';
import '../player/player_launch_request.dart';
import '../search/search_toolbar_state.dart';
import 'recent_index_scope.dart';

/// Shared with [AppShell] so the system back gesture closes the launcher
/// before it pops the page underneath.
final ValueNotifier<bool> gestureLauncherVisible = ValueNotifier<bool>(false);
VoidCallback? _closeVisibleGestureLauncher;

void closeGestureLauncher() {
  _closeVisibleGestureLauncher?.call();
}

/// Global two-finger pinch launcher. Opening requires only a small pinch in
/// either direction (12 logical pixels plus 2.5%); closing requires 10%
/// contraction. Using actual travel keeps the gesture easy on all screens.
class GestureLauncherScope extends ConsumerStatefulWidget {
  const GestureLauncherScope({
    super.key,
    required this.child,
    @visibleForTesting this.onAction,
  });

  final Widget child;
  final ValueChanged<LauncherAction>? onAction;

  @override
  ConsumerState<GestureLauncherScope> createState() =>
      _GestureLauncherScopeState();
}

class _GestureLauncherScopeState extends ConsumerState<GestureLauncherScope>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _scale = CurvedAnimation(
    parent: _animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Finger distance change that takes the launcher all the way from closed
  /// to open (or open to closed). The overlay tracks the fingers 1:1 within
  /// this range; a quick flick commits through the release velocity.
  static const double _openTravel = 60;
  static const double _closeTravel = 48;
  static const double _flingVelocity = 150;
  static const double _openReach = 0.16;
  static const double _closeReach = 0.3;
  static final SpringDescription _settleSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 1.0);

  /// Whether the launcher should end up open. While a drag is in progress the
  /// overlay may be partially visible even when this is false.
  bool _visible = false;
  bool _pinchActive = false;
  bool _pinchClosing = false;
  bool _pinchSignSet = false;
  double _pinchBase = 0;
  double _pinchSign = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _closeVisibleGestureLauncher = _close;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_closeVisibleGestureLauncher == _close) {
      _closeVisibleGestureLauncher = null;
      gestureLauncherVisible.value = false;
    }
    _animation.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (_visible || _animation.value > 0.001) {
      _close();
      return true;
    }
    return false;
  }

  void _onPinchStart() {
    _pinchActive = true;
    // A pinch may begin on the blank scrim. The scrim closes on the first
    // pointer-down before the second finger can win the gesture arena, so the
    // launcher is already in its reverse animation when onStart arrives. Treat
    // that as a closing gesture too, otherwise the remaining inward travel is
    // mistaken for an opener and the launcher pops back open.
    _pinchClosing = _visible || _animation.value > 0.001;
    _pinchBase = _animation.value;
    _pinchSignSet = false;
    _pinchSign = 1;
  }

  void _onPinchMove(double scale, double travel) {
    if (!_pinchActive) return;
    if (!_pinchSignSet) {
      if (travel.abs() < 2) return;
      _pinchSignSet = true;
      _pinchSign = travel >= 0 ? 1 : -1;
      // Interrupt whatever settle is running and continue from where it is.
      _animation.stop();
      _pinchBase = _animation.value;
    }
    double next;
    if (_pinchClosing) {
      // Only an inward pinch (fingers getting closer) closes; spreading keeps
      // the launcher open.
      next = travel >= 0 ? _pinchBase : _pinchBase + travel / _closeTravel;
    } else {
      // Spreading or pinching in both open, like the previous bidirectional
      // trigger, but now the panel follows the fingers.
      final along = travel * _pinchSign;
      next = _pinchBase + along / _openTravel;
    }
    _animation.value = next.clamp(0.0, 1.0);
  }

  void _onPinchEnd(double velocity) {
    if (!_pinchActive) return;
    _pinchActive = false;
    if (!_pinchSignSet) {
      // Fingers landed and lifted without moving: leave the state as is.
      if (!_visible && _animation.value <= 0.001) {
        _animation.stop();
        _animation.value = 0;
      } else if (_visible && _animation.value >= 0.999) {
        _animation.stop();
        _animation.value = 1;
      } else {
        _settle(open: _visible, velocity: 0);
      }
      return;
    }
    final value = _animation.value;
    final bool targetOpen;
    final double progressVelocity;
    if (_pinchClosing) {
      // Travel velocity is negative while closing; value moves with travel.
      progressVelocity = velocity / _closeTravel;
      if (velocity.abs() >= _flingVelocity) {
        targetOpen = velocity > 0;
      } else {
        targetOpen = value >= _closeReach;
      }
    } else {
      final alongVelocity = velocity * _pinchSign;
      progressVelocity = alongVelocity / _openTravel;
      if (alongVelocity.abs() >= _flingVelocity) {
        targetOpen = alongVelocity > 0;
      } else {
        targetOpen = value >= _openReach;
      }
    }
    _settle(open: targetOpen, velocity: progressVelocity);
  }

  void _settle({required bool open, double velocity = 0}) {
    if (_visible != open) {
      setState(() => _visible = open);
    }
    gestureLauncherVisible.value = open;
    final target = open ? 1.0 : 0.0;
    final current = _animation.value;
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _animation.value = target;
      return;
    }
    if ((current - target).abs() < 0.0001 && velocity.abs() < 0.01) {
      _animation.stop();
      _animation.value = target;
      return;
    }
    _animation.stop();
    _animation.animateWith(
      SpringSimulation(
        _settleSpring,
        current,
        target,
        velocity,
        snapToEnd: true,
      ),
    );
  }

  void _close() {
    if (!_visible && _animation.value <= 0.001) return;
    _pinchActive = false;
    _settle(open: false);
  }

  // A chosen action starts the next page transition right away; fading the
  // full-screen launcher (nine shadowed cards) on top of it doubles the work
  // every frame and makes the push look janky.
  void _dismissImmediately() {
    if (!_visible && _animation.value <= 0.001) return;
    _pinchActive = false;
    _animation.stop();
    _animation.value = 0;
    gestureLauncherVisible.value = false;
    setState(() => _visible = false);
  }

  void _openPlayer(PlayerLaunchPage page) {
    ref.read(playerLaunchRequestProvider.notifier).state =
        nextPlayerLaunchRequest(page);
    final router = GoRouter.maybeOf(context) ?? appRouter;
    if (router.routeInformationProvider.value.uri.path != '/player') {
      unawaited(router.push<void>('/player'));
    }
  }

  Future<void> _activate(LauncherAction action) async {
    _dismissImmediately();
    final testAction = widget.onAction;
    if (testAction != null) {
      // previous/next operate in place; everything else may navigate.
      if (action != LauncherAction.previous && action != LauncherAction.next) {
        closeRecentIndexPanel();
      }
      testAction(action);
      return;
    }
    // Navigating away from the current page must also dismiss the full-screen
    // recent index, which lives in the shell above the page routes.
    final navigates = switch (action) {
      LauncherAction.previous || LauncherAction.next => false,
      LauncherAction.current =>
        ref.read(playerControllerProvider).track != null,
      _ => true,
    };
    if (navigates) closeRecentIndexPanel();
    switch (action) {
      case LauncherAction.search:
        // Root is the online/discovery search, not the local library search.
        // The token also works when this page is already mounted.
        ref.read(searchLaunchRequestProvider.notifier).state++;
        appRouter.go('/');
      case LauncherAction.downloads:
        appRouter.go('/downloads');
      case LauncherAction.queue:
        _openPlayer(PlayerLaunchPage.queue);
      case LauncherAction.current:
        if (ref.read(playerControllerProvider).track == null) return;
        // Selecting the current song resumes a paused track before showing
        // its cover page.
        unawaited(ref.read(playerControllerProvider.notifier).resume());
        // Always request the cover page: when the player is already open its
        // three-page body may currently be showing the queue or lyrics.
        _openPlayer(PlayerLaunchPage.cover);
      case LauncherAction.lyrics:
        _openPlayer(PlayerLaunchPage.lyrics);
      case LauncherAction.console:
        appRouter.go('/debug');
      case LauncherAction.previous:
        await ref.read(playerControllerProvider.notifier).playPrevious();
      case LauncherAction.next:
        await ref.read(playerControllerProvider.notifier).playNext();
      case LauncherAction.settings:
        appRouter.go('/settings');
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = prism.LiquidGlassScope.of(context);
    final overlay = _LauncherOverlay(
      scale: _scale,
      onAction: _activate,
      onDismiss: _close,
    );
    final faded = glass
        ? prism.LiquidGlassFade(opacity: _scale, child: overlay)
        : FadeTransition(opacity: _scale, child: overlay);
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _TwoFingerPinchRecognizer:
            GestureRecognizerFactoryWithHandlers<_TwoFingerPinchRecognizer>(
              () => _TwoFingerPinchRecognizer(
                onStart: _onPinchStart,
                onMove: (scale, travel) => _onPinchMove(scale, travel),
                onEnd: _onPinchEnd,
              ),
              (_) {},
            ),
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          IgnorePointer(ignoring: !_visible, child: faded),
        ],
      ),
    );
  }
}

/// Takes over as soon as the second finger lands, before PageView, zoom and
/// scrollable recognizers can consume the sequence. A normal one-finger drag
/// is left to the page. Once accepted, the sequence ends cleanly on pointer-up
/// without rejecting an already-won arena (which stranded later taps).
class _TwoFingerPinchRecognizer extends OneSequenceGestureRecognizer {
  _TwoFingerPinchRecognizer({
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });

  final VoidCallback onStart;
  final void Function(double scale, double travel) onMove;
  final void Function(double travelVelocity) onEnd;
  final Map<int, Offset> _positions = {};
  bool _accepted = false;
  bool _ended = false;
  double _startDistance = 0;
  double _lastTravel = 0;
  double _travelVelocity = 0;
  Duration? _lastTimestamp;

  double get _distance {
    final points = _positions.values.toList(growable: false);
    return points.length < 2 ? 0 : (points[0] - points[1]).distance;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _positions[event.pointer] = event.position;
    if (_positions.length == 2 && !_accepted) {
      _accepted = true;
      _ended = false;
      _startDistance = _distance;
      _lastTravel = 0;
      _travelVelocity = 0;
      _lastTimestamp = null;
      resolve(GestureDisposition.accepted);
      onStart();
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _positions.remove(event.pointer);
      stopTrackingPointer(event.pointer);
      if (_accepted && !_ended && _positions.length < 2) {
        _ended = true;
        onEnd(_travelVelocity);
      }
      return;
    }
    if (event is PointerMoveEvent && _positions.containsKey(event.pointer)) {
      _positions[event.pointer] = event.position;
      if (_accepted && _startDistance >= 16 && _positions.length >= 2) {
        final travel = _distance - _startDistance;
        final timestamp = event.timeStamp;
        final last = _lastTimestamp;
        if (last != null) {
          final dt = (timestamp - last).inMicroseconds / 1000000;
          if (dt > 0) {
            final v = (travel - _lastTravel) / dt;
            _travelVelocity = _travelVelocity == 0
                ? v
                : _travelVelocity * 0.4 + v * 0.6;
          }
        }
        _lastTimestamp = timestamp;
        _lastTravel = travel;
        onMove(_distance / _startDistance, travel);
      }
    }
  }

  @override
  void rejectGesture(int pointer) {
    // Losing the first finger's arena to a scrollable must not erase its
    // position. The second finger can still win its own arena and start the
    // global pinch; pointer-up will perform the actual cleanup.
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _positions.clear();
    if (!_accepted) resolve(GestureDisposition.rejected);
    // Every new sequence must be able to win its own arena again.
    _accepted = false;
    _ended = false;
    _startDistance = 0;
    _lastTravel = 0;
    _travelVelocity = 0;
    _lastTimestamp = null;
  }

  @override
  String get debugDescription => 'global two-finger pinch';
}

enum LauncherAction {
  search,
  previous,
  downloads,
  queue,
  current,
  lyrics,
  console,
  next,
  settings,
}

class _LauncherOverlay extends StatelessWidget {
  const _LauncherOverlay({
    required this.scale,
    required this.onAction,
    required this.onDismiss,
  });

  final Animation<double> scale;
  final ValueChanged<LauncherAction> onAction;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: prism.PressDismissBarrier(
            onDismiss: onDismiss,
            color: scheme.scrim.withValues(alpha: dark ? 0.42 : 0.24),
            semanticsLabel: '关闭快捷启动',
          ),
        ),
        SafeArea(
          child: Center(
            child: ScaleTransition(
              scale: scale,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: prism.LiquidGlassGroup(
                    child: _LauncherGrid(onAction: onAction),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LauncherGrid extends StatelessWidget {
  const _LauncherGrid({required this.onAction});

  final ValueChanged<LauncherAction> onAction;

  static const _cards = [
    (LauncherAction.search, '搜索', AppGlyphs.search),
    (LauncherAction.previous, '上一首', _LauncherGlyphs.previous),
    (LauncherAction.downloads, '下载', _LauncherGlyphs.download),
    (LauncherAction.queue, '播放列表', _LauncherGlyphs.queue),
    (LauncherAction.current, '当前播放', _LauncherGlyphs.current),
    (LauncherAction.lyrics, '歌词', _LauncherGlyphs.lyrics),
    (LauncherAction.console, '控制台', AppGlyphs.code),
    (LauncherAction.next, '下一首', _LauncherGlyphs.next),
    (LauncherAction.settings, '设置', AppGlyphs.settings),
  ];

  @override
  Widget build(BuildContext context) {
    // Plain rows instead of a GridView: the spacing between cards stays
    // transparent to hit testing, so touching any blank spot dismisses.
    Widget row(int start) => Row(
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: _LauncherCard(
                action: _cards[start + i].$1,
                title: _cards[start + i].$2,
                glyph: _cards[start + i].$3,
                onAction: onAction,
              ),
            ),
          ),
        ],
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(0),
        const SizedBox(height: 12),
        row(3),
        const SizedBox(height: 12),
        row(6),
      ],
    );
  }
}

class _LauncherCard extends StatelessWidget {
  const _LauncherCard({
    required this.action,
    required this.title,
    required this.glyph,
    required this.onAction,
  });

  final LauncherAction action;
  final String title;
  final Glyph glyph;
  final ValueChanged<LauncherAction> onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final glass = prism.LiquidGlassScope.of(context);
    final cardKey = ValueKey('launcher-card-${action.name}');
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GlyphIcon(glyph, size: 26, color: scheme.primary),
        const SizedBox(height: 8),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
      ],
    );
    if (glass) {
      final prismScheme = prism.Theme.of(context).colorScheme;
      final radius = BorderRadius.circular(24);
      return prism.LiquidGlass(
        style: prism.LiquidGlassStyle.regular(prismScheme),
        borderRadius: radius,
        shadows: prism.menuShadows(prismScheme, 0.3),
        child: prism.PressSurface(
          key: cardKey,
          fill: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: radius),
          look: prism.PressLook.tint,
          foreground: scheme.onSurface,
          inkColor: scheme.onSurface,
          onPressed: () => onAction(action),
          clipsChild: true,
          child: SizedBox.expand(child: Center(child: content)),
        ),
      );
    }
    return GestureDetector(
      key: cardKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => onAction(action),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh.withValues(
            alpha: dark ? 0.84 : 0.92,
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.32),
          ),
        ),
        child: Center(child: content),
      ),
    );
  }
}

abstract final class _LauncherGlyphs {
  static const previous = Glyph([
    GlyphPath('M6 5V19 M18 6L9 12L18 18Z', role: GlyphRole.line),
  ]);
  static const next = Glyph([
    GlyphPath('M18 5V19 M6 6L15 12L6 18Z', role: GlyphRole.line),
  ]);
  static const download = Glyph([
    GlyphPath(
      'M12 4V15 M7.5 10.5L12 15L16.5 10.5 M5 15.5V19H19V15.5',
      role: GlyphRole.line,
    ),
  ]);
  static const queue = Glyph([
    GlyphPath(
      'M4 6H20 M4 12H14 M4 18H11 M17 15V20 M14 18L17 20L20 18',
      role: GlyphRole.line,
    ),
  ]);
  static const current = Glyph([
    GlyphCircle(12, 12, 8.5),
    GlyphPath('M10 16V8L16 6V14', role: GlyphRole.line),
    GlyphCircle(8.5, 16, 1.4),
    GlyphCircle(14.5, 14, 1.4),
  ]);
  static const lyrics = Glyph([
    GlyphPath('M5 4H19V20H5Z M8 8H16 M8 12H16 M8 16H12', role: GlyphRole.line),
  ]);
}
