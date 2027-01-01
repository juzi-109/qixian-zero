import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui/car_display_layout.dart';
import '../../core/storage/settings_store.dart';
import '../../theme/app_motion.dart';
import '../shell/player_transition.dart';
import 'player_controller.dart';
import 'player_launch_request.dart';
import 'zero_quick_mode.dart';
import 'widgets/album_cluster.dart';
import 'widgets/immersive_background.dart';
import 'widgets/immersive_album_art.dart';
import 'widgets/lyrics_panel.dart';
import 'widgets/playback_queue_sheet.dart';
import 'widgets/player_layout.dart';
import 'widgets/top_chrome_row.dart';
import 'widgets/transport_bar.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({
    super.key,
    required this.returnLocation,
    required this.progress,
    required this.active,
    required this.onDismissRequested,
  });

  final String returnLocation;

  /// Shell-owned reveal progress: 0 is the capsule, 1 is the full player.
  /// Background and controls follow separate phases of this same progress.
  final Animation<double> progress;

  /// True only while `/player` is the active route. The page stays mounted
  /// below that (during a pull, or parked at progress 0), so anything with
  /// side effects outside the page — error toasts, hit testing — must be
  /// gated on this.
  final bool active;

  /// Asks the shell to slide the page away and navigate to [target], or to
  /// the remembered return location when omitted.
  final void Function([String? target]) onDismissRequested;

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  final _bodyKey = GlobalKey<_NowPlayingBodyState>();
  int? _handledLaunchToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final request = ref.read(playerLaunchRequestProvider);
      if (request != null) _handleLaunchRequest(request);
    });
  }

  void _handleLaunchRequest(PlayerLaunchRequest request) {
    if (_handledLaunchToken == request.token) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      final applied = _bodyKey.currentState?.showLogicalPage(
        switch (request.page) {
          PlayerLaunchPage.queue => 0,
          PlayerLaunchPage.cover => 1,
          PlayerLaunchPage.lyrics => 2,
        },
      );
      if (applied == true) _handledLaunchToken = request.token;
    });
  }

  @override
  void didUpdateWidget(covariant PlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      final request = ref.read(playerLaunchRequestProvider);
      if (request != null) _handleLaunchRequest(request);
    }
    if (oldWidget.active && !widget.active) {
      // Leaving the player drops the quick mode, so the next visit starts from
      // the ordinary transport bar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(zeroQuickModeProvider.notifier).state = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PlayerLaunchRequest?>((playerLaunchRequestProvider), (
      _,
      request,
    ) {
      if (request == null) return;
      _handleLaunchRequest(request);
    });
    // Watch only what decides the page skeleton. `position` ticks every few
    // frames while playing; keeping it out of this watch stops the cover,
    // title and background from rebuilding on every tick.
    final showEmpty = ref.watch(
      playerControllerProvider.select((s) => s.track == null && !s.loading),
    );
    final immersive =
        !showEmpty &&
        MediaQuery.orientationOf(context) == Orientation.portrait &&
        !CarDisplayLayout.wideOf(context) &&
        ref.watch(
          settingsProvider.select(
            (s) => s.immersivePlayerEnabled && !s.carPadModeEnabled,
          ),
        );

    ref.listen<PlayerState>(playerControllerProvider, (prev, next) {
      // The page outlives the route, so without this guard a playback error
      // would raise a snack bar over whatever page the user is actually on.
      if (!widget.active) return;
      final error = next.error;
      if (error != null && error != prev?.error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), duration: const Duration(seconds: 3)),
        );
      }
    });

    // Back handling and pop scoping live in AppShell: this subtree is a
    // sibling of the route content rather than the route itself, so a
    // PopScope here would register against the shell's own ModalRoute.
    final chrome = SafeArea(
      key: const ValueKey('player-chrome'),
      child: Column(
        children: [
          TopChromeRow(onOpenSongs: () => widget.onDismissRequested('/songs')),
          Expanded(
            child: showEmpty
                ? const _EmptyPlayer()
                : _NowPlayingBody(key: _bodyKey, immersive: immersive),
          ),
        ],
      ),
    );
    final page = IgnorePointer(
      ignoring: !widget.active,
      child: Scaffold(
        key: PlayerTransitionScope.maybeOf(context)?.pageKey,
        backgroundColor: Colors.transparent,
        // The layer is pinned to the full screen height; letting the
        // keyboard resize it would re-run the backdrop's blur pipeline.
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              key: const ValueKey('player-backdrop'),
              child: FadeTransition(
                opacity: widget.progress.drive(const PlayerPhase(0, 0.12)),
                child: RepaintBoundary(
                  child: immersive
                      ? const ImmersiveAlbumBackdrop()
                      : ImmersiveBackground(revealProgress: widget.progress),
                ),
              ),
            ),
            FadeTransition(
              opacity: widget.progress.drive(const PlayerPhase(0.33, 0.86)),
              child: immersive
                  ? Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(colorScheme: const ColorScheme.dark()),
                      child: chrome,
                    )
                  : chrome,
            ),
          ],
        ),
      ),
    );
    if (!immersive || !widget.active) return page;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: page,
    );
  }
}

class _NowPlayingBody extends ConsumerStatefulWidget {
  const _NowPlayingBody({super.key, required this.immersive});

  final bool immersive;

  @override
  ConsumerState<_NowPlayingBody> createState() => _NowPlayingBodyState();
}

class _NowPlayingBodyState extends ConsumerState<_NowPlayingBody> {
  // Virtual loop: a large run of physical pages mapped via `index % 3`, with
  // the starting page in the middle. The user can never swipe to an edge in
  // normal use, so no jumpToPage is ever needed — every switch is a plain,
  // finger-following scroll. The old 5-page design jumped between duplicate
  // edge pages after every two swipes, which read as a visible "flash".
  // Logical order left→right: 0 = queue, 1 = album, 2 = lyrics.
  static const int _loopLogicalPages = 3;
  static const int _loopTotalPages = 3003; // 1001 cycles × 3
  static const int _loopStartPage = 1501; // 1501 % 3 == 1 → album

  late final PageController _pageController;
  final _queueLocate = QueueLocateRequest();
  int? _compactPagerPointer;
  Offset _compactPagerPointerDelta = Offset.zero;
  bool _compactPagerHorizontalDrag = false;
  bool _compactPagerScrolling = false;
  int? _handledPagerJumpToken;

  bool get _compactPagerMoving =>
      _compactPagerHorizontalDrag || _compactPagerScrolling;

  /// Applies a quick-entry page jump coming from the transport bar.
  ///
  /// The request can arrive before the pager is laid out (the very first frame
  /// after opening the player), so a failed attempt is retried once on the next
  /// frame instead of being dropped — that was why tapping the cover/lyrics
  /// entries looked dead while a paused track was on screen.
  void _applyPagerJump(PlayerPagerJump jump, {bool retry = true}) {
    if (_handledPagerJumpToken == jump.token) return;
    final target = switch (jump.page) {
      PlayerPagerPage.queue => 0,
      PlayerPagerPage.cover => 1,
      PlayerPagerPage.lyrics => 2,
    };
    if (showLogicalPage(target)) {
      _handledPagerJumpToken = jump.token;
      return;
    }
    if (!retry) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _applyPagerJump(jump, retry: false);
    });
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _loopStartPage);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool showLogicalPage(int logicalPage) {
    if (!_pageController.hasClients) return false;
    final targetPage = logicalPage.clamp(0, 2);
    if (targetPage == 0) {
      // Raise a one-shot request; the first queue page to lay out consumes it.
      // No setState here: the token lives in a shared object, so recycling
      // queue pages during swipes cannot repeat the deep-row jump.
      _queueLocate.request++;
    }
    final current = _pageController.page?.round() ?? _loopStartPage;
    final cycle = current ~/ _loopLogicalPages;
    var target = cycle * _loopLogicalPages + targetPage;
    if ((target - current).abs() > 1) {
      target = current + (targetPage - current % _loopLogicalPages);
    }
    if (target == current) return true;
    _animatePagerTo(target);
    return true;
  }

  void _animatePagerTo(int target) {
    // Mark the transition synchronously, before the animation's first frame.
    // Adjacent lyrics freeze their clocks and the queue defers its deep-row
    // locate instead of competing with the same frame's raster work.
    _setCompactPagerScrolling(true);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(target);
      _setCompactPagerScrolling(false);
      return;
    }
    unawaited(
      _pageController
          .animateToPage(
            target,
            duration: AppMotion.long,
            curve: AppMotion.emphasized,
          )
          .whenComplete(() {
            if (mounted) _setCompactPagerScrolling(false);
          }),
    );
  }

  void _openLyricsPage() {
    if (!_pageController.hasClients) return;
    // The cover is logical page 1; lyrics is the next page to the right.
    final current = _pageController.page?.round() ?? _loopStartPage;
    final target = current + 1;
    _animatePagerTo(target);
  }

  bool _handleCompactPagerScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      // Shared artwork lives above the pager, so return it before scrolling
      // to let the page's movement and clipping apply immediately.
      PlayerTransitionScope.maybeOf(context)?.cancelCoverFlight();
      if (notification.dragDetails == null) {
        _setCompactPagerScrolling(true);
      }
    } else if (notification is ScrollEndNotification) {
      _setCompactPagerScrolling(false);
    }
    return false;
  }

  void _handleCompactPagerPointerDown(PointerDownEvent event) {
    if (_compactPagerPointer != null) return;
    _compactPagerPointer = event.pointer;
    _compactPagerPointerDelta = Offset.zero;
  }

  void _handleCompactPagerPointerMove(PointerMoveEvent event) {
    if (_compactPagerPointer != event.pointer || _compactPagerHorizontalDrag) {
      return;
    }
    _compactPagerPointerDelta += event.delta;
    if (_compactPagerPointerDelta.dx.abs() >= 4 &&
        _compactPagerPointerDelta.dx.abs() >
            _compactPagerPointerDelta.dy.abs()) {
      _setCompactPagerHorizontalDrag(true);
    }
  }

  void _handleCompactPagerPointerEnd(PointerEvent event) {
    if (_compactPagerPointer != event.pointer) return;
    _compactPagerPointer = null;
    _compactPagerPointerDelta = Offset.zero;
    if (_compactPagerHorizontalDrag && _pageController.hasClients) {
      final page = _pageController.page;
      _compactPagerScrolling =
          page != null && (page - page.roundToDouble()).abs() > 0.001;
    }
    _setCompactPagerHorizontalDrag(false);
  }

  void _setCompactPagerHorizontalDrag(bool value) {
    if (_compactPagerHorizontalDrag == value) return;
    if (value) PlayerTransitionScope.maybeOf(context)?.cancelCoverFlight();
    final wasMoving = _compactPagerMoving;
    _compactPagerHorizontalDrag = value;
    if (wasMoving != _compactPagerMoving) setState(() {});
  }

  void _setCompactPagerScrolling(bool value) {
    if (_compactPagerScrolling == value) return;
    final wasMoving = _compactPagerMoving;
    _compactPagerScrolling = value;
    if (wasMoving != _compactPagerMoving) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final quickMode = ref.watch(zeroQuickModeProvider);
    ref.listen<PlayerPagerJump?>(playerPagerJumpProvider, (_, jump) {
      if (jump == null) return;
      _applyPagerJump(jump);
    });
    final carPadModeEnabled =
        ref.watch(
          settingsProvider.select((settings) => settings.carPadModeEnabled),
        ) ||
        CarDisplayLayout.wideOf(context);
    if (carPadModeEnabled) {
      return Padding(
        key: const ValueKey('player-wide-layout'),
        padding: const EdgeInsets.fromLTRB(
          playerWideOuterInset,
          8,
          playerWideOuterInset,
          18,
        ),
        child: Row(
          children: [
            Expanded(
              flex: 10,
              child: Column(
                children: [
                  const Expanded(
                    child: KeyedSubtree(
                      key: ValueKey('player-wide-album'),
                      child: AlbumPage(wide: true),
                    ),
                  ),
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: playerWideTransportMaxWidth,
                    ),
                    child: const TransportBar(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: playerWideColumnGap),
            const Expanded(
              flex: 11,
              child: KeyedSubtree(
                key: ValueKey('player-wide-lyrics'),
                child: LyricsPanel(),
              ),
            ),
          ],
        ),
      );
    }

    // Keep the lyrics' horizontal inset inside each row so their blur halos
    // have room before reaching the pager clips. Text starts at the same
    // position as the progress track, including the slider's own inset.
    // The immersive artwork reaches both edges. Keep all text and controls
    // aligned to the same insets in either mode.
    final outerInset = widget.immersive ? 0.0 : playerCompactOuterInset;
    final contentInset =
        playerCompactOuterInset + playerContentInset - outerInset;
    return Padding(
      padding: EdgeInsets.fromLTRB(outerInset, 4, outerInset, 14),
      child: Column(
        children: [
          Expanded(
            child: GestureDetector(
              // Tapping empty space leaves quick mode. Only a tap recogniser is
              // registered, so horizontal paging and vertical lyric scrolling
              // keep winning their own gestures.
              key: const ValueKey('player-quick-exit-area'),
              behavior: HitTestBehavior.opaque,
              onTap: quickMode
                  ? () {
                      unawaited(HapticFeedback.lightImpact());
                      ref.read(zeroQuickModeProvider.notifier).state = false;
                    }
                  : null,
              child: NotificationListener<OverscrollIndicatorNotification>(
                key: const ValueKey('player-compact-pager-edge-guard'),
                onNotification: (notification) {
                  if (notification.depth == 0) {
                    notification.disallowIndicator();
                  }
                  return false;
                },
                child: Listener(
                  key: const ValueKey('player-compact-pager-pointer-guard'),
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _handleCompactPagerPointerDown,
                  onPointerMove: _handleCompactPagerPointerMove,
                  onPointerUp: _handleCompactPagerPointerEnd,
                  onPointerCancel: _handleCompactPagerPointerEnd,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _handleCompactPagerScroll,
                    child: PageView.builder(
                      key: const ValueKey('player-compact-pager'),
                      controller: _pageController,
                      clipBehavior: Clip.hardEdge,
                      itemCount: _loopTotalPages,
                      // Virtual loop: map physical page → one of the three
                      // logical pages. No onPageChanged / jumpToPage — swiping
                      // is always a normal, continuous, finger-following scroll.
                      itemBuilder: (context, index) {
                        switch (index % _loopLogicalPages) {
                          case 0:
                            // Queue (left of the cover).
                            return Padding(
                              key: ValueKey('player-loop-queue-$index'),
                              padding: EdgeInsets.symmetric(
                                horizontal: widget.immersive ? 0 : contentInset,
                              ),
                              // The queue page's bottom pill lines up with the
                              // lyrics translation toggle: the outer padding
                              // supplies contentInset, the page adds the track
                              // inset (or both when immersive has no outer pad).
                              child: PlaybackQueuePage(
                                horizontalPadding: widget.immersive
                                    ? contentInset + playerProgressTrackInset
                                    : playerProgressTrackInset,
                                locate: _queueLocate,
                                deferLocate: _compactPagerMoving,
                              ),
                            );
                          case 2:
                            // Lyrics (right of the cover).
                            return ClipRect(
                              key: ValueKey('player-loop-lyrics-$index'),
                              clipBehavior: Clip.hardEdge,
                              child: LyricsPanel(
                                edgeFadeEnabled: !_compactPagerMoving,
                                documentLive: !_compactPagerMoving,
                                horizontalPadding:
                                    contentInset + playerProgressTrackInset,
                              ),
                            );
                          case 1:
                          default:
                            // Cover.
                            return ClipRect(
                              key: ValueKey('player-compact-album-clip-$index'),
                              clipBehavior: Clip.hardEdge,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: widget.immersive
                                      ? 0
                                      : playerContentInset,
                                ),
                                child: AlbumPage(
                                  onOpenLyrics: _openLyricsPage,
                                  immersive: widget.immersive,
                                  cornerPadding: widget.immersive
                                      ? contentInset + playerProgressTrackInset
                                      : playerProgressTrackInset,
                                ),
                              ),
                            );
                        }
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: contentInset),
            child: const TransportBar(),
          ),
        ],
      ),
    );
  }
}

class _EmptyPlayer extends StatelessWidget {
  const _EmptyPlayer();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_note_rounded,
              size: 56,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 14),
            Text(
              '没有正在播放的歌曲哦',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
