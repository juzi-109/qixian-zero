import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/glyph.dart';
import 'package:prism_ui/icons/glyph_icon.dart';
import 'package:prism_ui/icons/prism_glyphs.dart';

import '../../router.dart';
import '../player/player_controller.dart';
import '../player/player_launch_request.dart';
import '../search/search_toolbar_state.dart';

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
    with SingleTickerProviderStateMixin {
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

  bool _visible = false;
  bool _openedDuringPinch = false;

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  void _onPinchStart() {
    _openedDuringPinch = false;
  }

  void _onPinchMove(double scale, double travel) {
    final movedEnough =
        travel.abs() >= 12 && (scale >= 1.025 || scale <= 0.975);
    if (!_visible && !_openedDuringPinch && movedEnough) {
      _openedDuringPinch = true;
      setState(() => _visible = true);
      _animation.forward();
    } else if (_visible && !_openedDuringPinch && scale < 0.9) {
      // Once this gesture closes the launcher, its remaining inward movement
      // must not immediately reopen it through the bidirectional opener.
      _openedDuringPinch = true;
      _close();
    }
  }

  void _onPinchEnd() {
    // A gesture may only open or close the launcher once.
    _openedDuringPinch = false;
  }

  void _close() {
    if (!_visible) return;
    setState(() => _visible = false);
    _animation.reverse();
  }

  void _openPlayer(PlayerLaunchPage page) {
    ref.read(playerLaunchRequestProvider.notifier).state =
        nextPlayerLaunchRequest(page);
    if (appRouter.routeInformationProvider.value.uri.path != '/player') {
      unawaited(appRouter.push<void>('/player'));
    }
  }

  Future<void> _activate(LauncherAction action) async {
    _close();
    final testAction = widget.onAction;
    if (testAction != null) {
      testAction(action);
      return;
    }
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
          IgnorePointer(
            ignoring: !_visible,
            child: FadeTransition(
              opacity: _scale,
              child: _LauncherOverlay(
                scale: _scale,
                onAction: _activate,
                onDismiss: _close,
              ),
            ),
          ),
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
  final VoidCallback onEnd;
  final Map<int, Offset> _positions = {};
  bool _accepted = false;
  double _startDistance = 0;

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
      _startDistance = _distance;
      resolve(GestureDisposition.accepted);
      onStart();
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _positions.remove(event.pointer);
      stopTrackingPointer(event.pointer);
      return;
    }
    if (event is PointerMoveEvent && _positions.containsKey(event.pointer)) {
      _positions[event.pointer] = event.position;
      if (_accepted && _startDistance >= 16) {
        onMove(_distance / _startDistance, _distance - _startDistance);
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
    _startDistance = 0;
    onEnd();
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onDismiss,
      child: ColoredBox(
        color: scheme.scrim.withValues(alpha: 0.72),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '快捷启动',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.inversePrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 18),
                    ScaleTransition(
                      scale: scale,
                      child: GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 3,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 0.88,
                        children: [
                          _LauncherCard(
                            action: LauncherAction.search,
                            title: '搜索',
                            glyph: AppGlyphs.search,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.previous,
                            title: '上一首',
                            glyph: _LauncherGlyphs.previous,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.downloads,
                            title: '下载',
                            glyph: _LauncherGlyphs.download,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.queue,
                            title: '播放列表',
                            glyph: _LauncherGlyphs.queue,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.current,
                            title: '当前播放',
                            glyph: _LauncherGlyphs.current,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.lyrics,
                            title: '歌词',
                            glyph: _LauncherGlyphs.lyrics,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.console,
                            title: '控制台',
                            glyph: AppGlyphs.code,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.next,
                            title: '下一首',
                            glyph: _LauncherGlyphs.next,
                            onAction: onAction,
                          ),
                          _LauncherCard(
                            action: LauncherAction.settings,
                            title: '设置',
                            glyph: AppGlyphs.settings,
                            onAction: onAction,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      '点击空白或双指向内捏合返回',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.inversePrimary.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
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
    return GestureDetector(
      key: ValueKey('launcher-card-${action.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onAction(action),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest.withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(glyph, size: 28, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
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
