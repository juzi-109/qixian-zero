import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/enums.dart';
import '../../core/ui/app_scrollbar.dart';
import '../../core/models/online_collection_kind.dart';
import '../../core/models/playlist_summary.dart';
import '../../router.dart';
import '../downloads/download_history_entry.dart';
import '../player/player_controller.dart';
import '../player/player_launch_request.dart';
import '../player/recent_playlist_store.dart';
import '../player/recent_play_store.dart';
import '../playlists/playlist_cover_image.dart';
import '../playlists/playlist_models.dart';
import '../playlists/playlist_store.dart';
import '../playlists/widgets/playlist_artwork.dart';
import '../search/widgets/quality_picker_sheet.dart';
import 'shell_bottom_area.dart';

/// Width of the left/right edge band that listens for an up/down swipe.
const double recentIndexEdgeZoneWidth = 48;

/// Vertical travel needed before the edge index opens. It sits below Flutter's
/// normal touch slop (18) so vertical edge motion claims the gesture arena
/// before page scrollables or horizontal pagers can accept it.
const double recentIndexEdgeSwipeDistance = 12;

enum RecentIndexSide { left, right }

/// Shared with [AppShell] so the system back button closes the panel first
/// instead of leaving the current page.
final ValueNotifier<bool> recentIndexPanelVisible = ValueNotifier<bool>(false);
VoidCallback? _closeVisibleRecentIndexPanel;

void closeRecentIndexPanel() {
  _closeVisibleRecentIndexPanel?.call();
}

class RecentIndexScope extends ConsumerStatefulWidget {
  const RecentIndexScope({
    super.key,
    required this.child,
    this.onPlaylistSelected,
    this.onSongSelected,
    this.onOnlinePlaylistSelected,
    this.onSongDownload,
    this.onScrollNotification,
  });

  final Widget child;

  /// Test hooks. When omitted, the default router/player actions are used.
  final ValueChanged<LocalPlaylist>? onPlaylistSelected;
  final ValueChanged<DownloadHistoryEntry>? onSongSelected;
  final ValueChanged<RecentPlayedPlaylist>? onOnlinePlaylistSelected;
  final ValueChanged<DownloadHistoryEntry>? onSongDownload;

  /// Allows the shell to drive its bottom controls from scrolling inside the
  /// full-screen index, since this layer sits above the shell content.
  final bool Function(ScrollNotification notification)? onScrollNotification;

  @override
  ConsumerState<RecentIndexScope> createState() => _RecentIndexScopeState();
}

class _RecentIndexScopeState extends ConsumerState<RecentIndexScope>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Finger travel from closed to fully open. Short flicks still open through
  /// the release velocity, so opening stays light while the panel tracks the
  /// finger 1:1 in between.
  static const double _openTravel = 140;
  static const double _panelCloseTravel = 220;
  static const double _flingVelocity = 320;
  static const double _openReach = 0.28;
  static const double _closeReach = 0.72;
  static final SpringDescription _settleSpring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: 1.0);

  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 170),
  );
  late final Animation<double> _curved = CurvedAnimation(
    parent: _animation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Whether the panel should end up open. While a drag is in progress the
  /// panel can be partially visible even when this is false.
  bool _openTarget = false;
  RecentIndexSide _side = RecentIndexSide.left;
  bool _dragging = false;
  bool _dragClosing = false;
  bool _dragSignSet = false;
  double _dragStartY = 0;
  double _dragBase = 0;
  double _dragSign = 1;
  bool _panelDragging = false;
  double _panelDragBase = 0;
  double _panelDragOffset = 0;
  double _exitDirection = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _closeVisibleRecentIndexPanel = _close;
    _animation.addStatusListener((status) {
      // Drop the hidden panel (and its cover images) once the exit animation
      // finishes so the overlay stays lightweight while closed.
      if (status == AnimationStatus.dismissed && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_closeVisibleRecentIndexPanel == _close) {
      _closeVisibleRecentIndexPanel = null;
      recentIndexPanelVisible.value = false;
    }
    _animation.dispose();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (_openTarget || _animation.value > 0.001) {
      _close();
      return true;
    }
    return false;
  }

  RecentIndexSide? _edgeAt(Offset position) {
    if (!mounted) return null;
    final width = MediaQuery.sizeOf(context).width;
    if (position.dx <= recentIndexEdgeZoneWidth) {
      return RecentIndexSide.left;
    }
    if (position.dx >= width - recentIndexEdgeZoneWidth) {
      return RecentIndexSide.right;
    }
    return null;
  }

  void _handleEdgeDragStart(
    RecentIndexSide side,
    double startY,
    double currentY,
  ) {
    _animation.stop();
    _dragging = true;
    // Fully open drags move toward closed; anything not fully open (hidden,
    // closing or still opening) lets the finger pull it open from where it is.
    _dragClosing = _openTarget && _animation.value > 0.999;
    _dragBase = _animation.value.clamp(0.0, 1.0);
    _dragStartY = startY;
    final dy = currentY - startY;
    _dragSign = dy >= 0 ? 1 : -1;
    _dragSignSet = true;
    if (_side != side) {
      setState(() => _side = side);
    }
    _exitDirection = side == RecentIndexSide.left ? -1.0 : 1.0;
    _applyEdgeDrag(currentY);
  }

  void _handleEdgeDragUpdate(double currentY) {
    if (!_dragging) return;
    _applyEdgeDrag(currentY);
  }

  void _applyEdgeDrag(double currentY) {
    if (!_dragSignSet) return;
    final along = (currentY - _dragStartY) * _dragSign;
    final delta = along / _openTravel;
    final next = _dragClosing ? _dragBase - delta : _dragBase + delta;
    _animation.value = next.clamp(0.0, 1.0);
  }

  void _handleEdgeDragEnd(double velocityDy) {
    if (!_dragging) return;
    _dragging = false;
    final value = _animation.value;
    final alongVelocity = velocityDy * _dragSign;
    // Velocity in progress units per second: positive moves toward open.
    final progressVelocity = _dragClosing
        ? -alongVelocity / _openTravel
        : alongVelocity / _openTravel;
    final bool targetOpen;
    if ((progressVelocity * _openTravel).abs() >= _flingVelocity) {
      targetOpen = progressVelocity > 0;
    } else {
      targetOpen = _dragClosing ? value >= _closeReach : value >= _openReach;
    }
    _settle(open: targetOpen, velocity: progressVelocity);
  }

  void _handlePanelDragStart(DragStartDetails details) {
    if (!_openTarget) return;
    _animation.stop();
    _panelDragging = true;
    _panelDragBase = _animation.value.clamp(0.0, 1.0);
    _panelDragOffset = 0;
  }

  void _handlePanelDragUpdate(DragUpdateDetails details) {
    if (!_panelDragging) return;
    final delta = details.primaryDelta ?? 0;
    _panelDragOffset += delta;
    if (delta.abs() > 0.5 && _exitDirection != (delta > 0 ? 1.0 : -1.0)) {
      setState(() => _exitDirection = delta > 0 ? 1.0 : -1.0);
    }
    final next = _panelDragBase - _panelDragOffset.abs() / _panelCloseTravel;
    _animation.value = next.clamp(0.0, 1.0);
  }

  void _handlePanelDragEnd(DragEndDetails details) {
    if (!_panelDragging) return;
    _panelDragging = false;
    final value = _animation.value;
    final velocity = details.primaryVelocity ?? 0;
    final sign = _panelDragOffset >= 0 ? 1.0 : -1.0;
    final alongVelocity = velocity * sign;
    final progressVelocity = -alongVelocity / _panelCloseTravel;
    final bool targetOpen;
    if (alongVelocity.abs() >= _flingVelocity) {
      targetOpen = alongVelocity < 0;
    } else {
      targetOpen = value >= _closeReach;
    }
    _settle(open: targetOpen, velocity: progressVelocity);
  }

  void _handlePanelDragCancel() {
    if (!_panelDragging) return;
    _panelDragging = false;
    _settle(open: true);
  }

  void _settle({required bool open, double velocity = 0}) {
    final changed = _openTarget != open;
    if (changed) {
      setState(() {
        _openTarget = open;
        if (open) {
          _exitDirection = _side == RecentIndexSide.left ? -1.0 : 1.0;
        }
      });
    }
    recentIndexPanelVisible.value = open;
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
      if (!open && mounted) setState(() {});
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
    if (!_openTarget && _animation.value <= 0.001) {
      recentIndexPanelVisible.value = false;
      return;
    }
    _dragging = false;
    _panelDragging = false;
    _settle(open: false);
  }

  void _activatePlaylist(LocalPlaylist playlist) {
    _close();
    final callback = widget.onPlaylistSelected;
    if (callback != null) {
      callback(playlist);
      return;
    }
    appRouter.go('/playlists/${playlist.id}');
  }

  void _activateOnlinePlaylist(RecentPlayedPlaylist entry) {
    _close();
    final callback = widget.onOnlinePlaylistSelected;
    if (callback != null) {
      callback(entry);
      return;
    }
    final source = MusicSource.tryFromCode(entry.sourceCode ?? '');
    if (source == null || source == MusicSource.all) return;
    final kind = OnlineCollectionKind.values.firstWhere(
      (value) => value.name == entry.collectionKind,
      orElse: () => OnlineCollectionKind.playlist,
    );
    final segment = switch (kind) {
      OnlineCollectionKind.playlist => 'playlists',
      OnlineCollectionKind.leaderboard => 'leaderboards',
      OnlineCollectionKind.artist => 'artists',
      OnlineCollectionKind.album => 'albums',
    };
    final summary = PlaylistSummary(
      id: entry.id,
      name: entry.name,
      source: source,
      coverUrl: entry.coverUrl,
      trackCount: entry.trackCount,
    );
    appRouter.go(
      '/discover/$segment/${source.code}/${entry.id}',
      extra: summary,
    );
  }

  void _activateSong(DownloadHistoryEntry entry) {
    _close();
    final callback = widget.onSongSelected;
    if (callback != null) {
      callback(entry);
      return;
    }
    final player = ref.read(playerControllerProvider.notifier);
    final playerState = ref.read(playerControllerProvider);
    if (!_isCurrentTrack(entry, playerState.track)) {
      unawaited(player.playSingleQueueEntry(entry));
    } else if (!playerState.playing) {
      // Tapping the already-selected song resumes it instead of only opening
      // the player page.
      unawaited(player.resume());
    }
    ref.read(playerLaunchRequestProvider.notifier).state =
        nextPlayerLaunchRequest(PlayerLaunchPage.cover);
    final router = GoRouter.maybeOf(context) ?? appRouter;
    if (router.routeInformationProvider.value.uri.path != '/player') {
      unawaited(router.push<void>('/player'));
    }
  }

  void _removePlayedPlaylist(_PlayedPlaylistItem item) {
    unawaited(
      ref.read(recentPlayedPlaylistsProvider.notifier).remove(item.entry),
    );
  }

  void _removeCreatedPlaylist(LocalPlaylist playlist) {
    unawaited(ref.read(localPlaylistsProvider.notifier).delete(playlist.id));
  }

  void _downloadSong(DownloadHistoryEntry entry) {
    final callback = widget.onSongDownload;
    if (callback != null) {
      callback(entry);
      return;
    }
    final music = entry.musicInfo;
    if (music == null) return;
    unawaited(showQualityPickerSheet(context, music));
  }

  bool _isCurrentTrack(DownloadHistoryEntry entry, PlayerTrack? track) {
    if (track == null) return false;
    final path = entry.savedPath?.trim();
    if (path != null && path.isNotEmpty && track.localPath == path) {
      return true;
    }
    final music = entry.musicInfo;
    if (music != null &&
        track.id == '${music.source.code}:${music.id}:remote') {
      return true;
    }
    return false;
  }

  List<LocalPlaylist> _recentPlaylists(List<LocalPlaylist> playlists) {
    final sorted = playlists.toList(growable: false)
      ..sort((a, b) {
        final created = b.createdAt.compareTo(a.createdAt);
        if (created != 0) return created;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    // The created-playlist section is intentionally unlimited so every
    // playlist can be managed/removed from the recent index.
    return List<LocalPlaylist>.unmodifiable(sorted);
  }

  List<_PlayedPlaylistItem> _recentPlayedPlaylists(
    List<LocalPlaylist> playlists,
    List<RecentPlayedPlaylist> recents,
  ) {
    final byId = {for (final playlist in playlists) playlist.id: playlist};
    final result = <_PlayedPlaylistItem>[];
    for (final recent in recents) {
      if (recent.isLocal) {
        final playlist = byId[recent.id];
        if (playlist != null) {
          result.add(_PlayedPlaylistItem(entry: recent, local: playlist));
        }
      } else {
        result.add(_PlayedPlaylistItem(entry: recent));
      }
      if (result.length >= 5) break;
    }
    return List<_PlayedPlaylistItem>.unmodifiable(result);
  }

  @override
  Widget build(BuildContext context) {
    final allPlaylists = ref.watch(localPlaylistsProvider);
    final playlists = _recentPlaylists(allPlaylists);
    final playedPlaylists = _recentPlayedPlaylists(
      allPlaylists,
      ref.watch(recentPlayedPlaylistsProvider),
    );

    final recentPlays = ref.watch(recentPlaysProvider);
    final scheme = Theme.of(context).colorScheme;
    final panel = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _handlePanelDragStart,
      onHorizontalDragUpdate: _handlePanelDragUpdate,
      onHorizontalDragEnd: _handlePanelDragEnd,
      onHorizontalDragCancel: _handlePanelDragCancel,
      child: Material(
        color: scheme.surface,
        child: SafeArea(
          bottom: false,
          child: _RecentIndexPanel(
            key: const ValueKey('recent-index-panel'),
            playedPlaylists: playedPlaylists,
            createdPlaylists: playlists,
            songs: recentPlays,
            onPlaylistTap: _activatePlaylist,
            onOnlinePlaylistTap: _activateOnlinePlaylist,
            onSongTap: _activateSong,
            onSongDownload: _downloadSong,
            onPlayedPlaylistRemove: _removePlayedPlaylist,
            onCreatedPlaylistRemove: _removeCreatedPlaylist,
            onClose: _close,
            onScrollNotification: widget.onScrollNotification,
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        AnimatedBuilder(
          animation: _animation,
          child: panel,
          builder: (context, child) {
            final value = _animation.value;
            if (value <= 0.001 && !_openTarget) {
              return const SizedBox.shrink();
            }
            final eased = _curved.value.clamp(0.0, 1.0);
            final direction = _exitDirection * 1.08;
            return IgnorePointer(
              ignoring: !_openTarget,
              child: FractionalTranslation(
                translation: Offset(direction * (1 - eased), 0),
                child: Opacity(opacity: eased, child: child),
              ),
            );
          },
        ),
        // The edge strips are painted above the page so their pointer routes
        // are registered before any page scrollable. A fast swipe that jumps
        // past the touch slop in one frame then still reaches this recognizer
        // first and wins the gesture arena.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: recentIndexEdgeZoneWidth,
          child: _buildEdgeStrip(),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: recentIndexEdgeZoneWidth,
          child: _buildEdgeStrip(),
        ),
      ],
    );
  }

  Widget _buildEdgeStrip() {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        _EdgeSwipeRecognizer:
            GestureRecognizerFactoryWithHandlers<_EdgeSwipeRecognizer>(
              () => _EdgeSwipeRecognizer(
                edgeFor: _edgeAt,
                onStart: _handleEdgeDragStart,
                onUpdate: _handleEdgeDragUpdate,
                onEnd: _handleEdgeDragEnd,
              ),
              (instance) {
                instance
                  ..edgeFor = _edgeAt
                  ..onStart = _handleEdgeDragStart
                  ..onUpdate = _handleEdgeDragUpdate
                  ..onEnd = _handleEdgeDragEnd;
              },
            ),
      },
      child: const SizedBox.expand(),
    );
  }
}

class _EdgeSwipeRecognizer extends OneSequenceGestureRecognizer {
  _EdgeSwipeRecognizer({
    required this.edgeFor,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  RecentIndexSide? Function(Offset position) edgeFor;
  void Function(RecentIndexSide side, double startY, double currentY) onStart;
  void Function(double currentY) onUpdate;
  void Function(double velocityY) onEnd;

  int? _pointer;
  Offset? _start;
  RecentIndexSide? _side;
  VelocityTracker? _tracker;
  bool _accepted = false;
  bool _rejected = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    // A touch on the draggable scrollbar thumb belongs to the scrollbar; let
    // it win instead of opening/steering the recent index mid-drag.
    if (isPointerOverAppScrollbarThumb(event.position, event.kind)) {
      stopTrackingPointer(event.pointer);
      resolve(GestureDisposition.rejected);
      return;
    }
    if (_pointer != null) {
      stopTrackingPointer(event.pointer);
      if (!_accepted) {
        _reset();
        resolve(GestureDisposition.rejected);
      }
      return;
    }
    final side = edgeFor(event.position);
    if (side == null) {
      stopTrackingPointer(event.pointer);
      resolve(GestureDisposition.rejected);
      return;
    }
    _pointer = event.pointer;
    _start = event.position;
    _side = side;
    _accepted = false;
    _rejected = false;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      final velocity = event is PointerUpEvent
          ? (_tracker?.getVelocity().pixelsPerSecond.dy ?? 0)
          : 0.0;
      if (_accepted) {
        onEnd(velocity);
      }
      stopTrackingPointer(event.pointer);
      return;
    }
    if (event is! PointerMoveEvent) return;
    _tracker?.addPosition(event.timeStamp, event.position);
    final start = _start;
    if (start == null) return;
    if (_accepted) {
      onUpdate(event.position.dy);
      return;
    }
    if (_rejected) return;
    final vertical = (event.position.dy - start.dy).abs();
    // Decide direction purely by which axis crosses its threshold first, just
    // like Flutter's own vertical vs. horizontal drag recognizers. Requiring a
    // steep vertical ratio made slightly diagonal edge swipes lose the arena
    // to scrollables and pagers that accept at touch slop.
    if (vertical >= recentIndexEdgeSwipeDistance) {
      _accepted = true;
      resolve(GestureDisposition.accepted);
      onStart(_side ?? RecentIndexSide.left, start.dy, event.position.dy);
    }
  }

  @override
  void rejectGesture(int pointer) {
    // Keep tracking the pointer until it lifts so its route and arena entry are
    // released through the normal pointer-up path. Resetting here used to
    // strand the tracked pointer and permanently disable the edge gesture.
    if (pointer == _pointer) _rejected = true;
    super.rejectGesture(pointer);
  }

  void _reset() {
    _pointer = null;
    _start = null;
    _side = null;
    _tracker = null;
    _accepted = false;
    _rejected = false;
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    final shouldReject = !_accepted && !_rejected;
    _reset();
    if (shouldReject) resolve(GestureDisposition.rejected);
  }

  @override
  String get debugDescription => 'global edge vertical swipe';
}

class _PlayedPlaylistItem {
  const _PlayedPlaylistItem({required this.entry, this.local});

  final RecentPlayedPlaylist entry;
  final LocalPlaylist? local;

  String get displayId => local?.id ?? entry.id;
  String get title {
    final localName = local?.name.trim() ?? '';
    if (localName.isNotEmpty) return localName;
    return entry.name.trim().isEmpty ? '未知歌单' : entry.name.trim();
  }

  int get trackCount => local?.tracks.length ?? entry.trackCount;
}

class _RecentIndexPanel extends StatelessWidget {
  const _RecentIndexPanel({
    super.key,
    required this.playedPlaylists,
    required this.createdPlaylists,
    required this.songs,
    required this.onPlaylistTap,
    required this.onOnlinePlaylistTap,
    required this.onSongTap,
    required this.onSongDownload,
    required this.onPlayedPlaylistRemove,
    required this.onCreatedPlaylistRemove,
    required this.onClose,
    this.onScrollNotification,
  });

  final List<_PlayedPlaylistItem> playedPlaylists;
  final List<LocalPlaylist> createdPlaylists;
  final List<DownloadHistoryEntry> songs;
  final ValueChanged<LocalPlaylist> onPlaylistTap;
  final ValueChanged<RecentPlayedPlaylist> onOnlinePlaylistTap;
  final ValueChanged<DownloadHistoryEntry> onSongTap;
  final ValueChanged<DownloadHistoryEntry> onSongDownload;
  final ValueChanged<_PlayedPlaylistItem> onPlayedPlaylistRemove;
  final ValueChanged<LocalPlaylist> onCreatedPlaylistRemove;
  final VoidCallback onClose;
  final bool Function(ScrollNotification notification)? onScrollNotification;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomPadding = ShellBottomArea.revealPaddingOf(context).bottom;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '最近索引',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '最近播放与最近创建',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('recent-index-close'),
                  onPressed: onClose,
                  icon: Icon(
                    Icons.close_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  tooltip: '关闭',
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: onScrollNotification ?? (_) => false,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 24 + bottomPadding),
                children: [
                  const _SectionLabel('最近播放歌曲'),
                  if (songs.isEmpty)
                    const _EmptyHint('暂无最近播放的歌曲')
                  else
                    for (var index = 0; index < songs.length; index++) ...[
                      _RecentTile(
                        key: ValueKey('recent-index-song-$index'),
                        cover: PlaylistTrackArtwork(
                          localPath: songs[index].savedPath,
                          picUrl: _songPicUrl(songs[index]),
                          size: 42,
                          radius: 12,
                          placeholder: _CoverFallback(
                            icon: Icons.music_note_rounded,
                          ),
                        ),
                        title: songs[index].name.trim().isEmpty
                            ? '未知歌曲'
                            : songs[index].name.trim(),
                        subtitle: songs[index].singer.trim().isEmpty
                            ? '未知歌手'
                            : songs[index].singer.trim(),
                        trailing: IconButton(
                          key: ValueKey('recent-index-song-download-$index'),
                          onPressed: songs[index].musicInfo == null
                              ? null
                              : () => onSongDownload(songs[index]),
                          icon: Icon(
                            Icons.download_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                          tooltip: '下载',
                        ),
                        onTap: () => onSongTap(songs[index]),
                      ),
                      const SizedBox(height: 8),
                    ],
                  const SizedBox(height: 10),
                  const _SectionLabel('最近播放歌单'),
                  if (playedPlaylists.isEmpty)
                    const _EmptyHint('暂无最近播放的歌单')
                  else
                    for (final item in playedPlaylists) ...[
                      _RecentTile(
                        key: ValueKey(
                          'recent-index-played-playlist-${item.displayId}',
                        ),
                        cover: item.local != null
                            ? PlaylistCover(
                                playlist: item.local!,
                                size: 42,
                                radius: 12,
                                placeholder: const _CoverFallback(
                                  icon: Icons.playlist_play_rounded,
                                ),
                              )
                            : PlaylistCoverImage(
                                url: item.entry.coverUrl,
                                size: 42,
                                radius: 12,
                                placeholder: const _CoverFallback(
                                  icon: Icons.playlist_play_rounded,
                                ),
                              ),
                        title: item.title,
                        subtitle: item.trackCount > 0
                            ? '${item.trackCount} 首歌曲'
                            : '歌单',
                        trailing: IconButton(
                          key: ValueKey(
                            'recent-index-played-playlist-remove-${item.displayId}',
                          ),
                          onPressed: () => onPlayedPlaylistRemove(item),
                          icon: Icon(
                            Icons.remove_circle_outline_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                          tooltip: '从最近索引移除',
                        ),
                        onTap: () {
                          final local = item.local;
                          if (local != null) {
                            onPlaylistTap(local);
                          } else {
                            onOnlinePlaylistTap(item.entry);
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                  const SizedBox(height: 10),
                  const _SectionLabel('最近创建歌单'),
                  if (createdPlaylists.isEmpty)
                    const _EmptyHint('暂无最近创建的歌单')
                  else
                    for (final playlist in createdPlaylists) ...[
                      _RecentTile(
                        key: ValueKey('recent-index-playlist-${playlist.id}'),
                        cover: PlaylistCover(
                          playlist: playlist,
                          size: 42,
                          radius: 12,
                          placeholder: const _CoverFallback(
                            icon: Icons.queue_music_rounded,
                          ),
                        ),
                        title: playlist.name,
                        subtitle: '${playlist.tracks.length} 首歌曲',
                        trailing: IconButton(
                          key: ValueKey(
                            'recent-index-playlist-remove-${playlist.id}',
                          ),
                          onPressed: () => onCreatedPlaylistRemove(playlist),
                          icon: Icon(
                            Icons.remove_circle_outline_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                          tooltip: '删除歌单',
                        ),
                        onTap: () => onPlaylistTap(playlist),
                      ),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
    );
  }
}

String? _songPicUrl(DownloadHistoryEntry entry) {
  final direct = entry.picUrl?.trim();
  if (direct != null && direct.isNotEmpty) return direct;
  final meta = entry.musicInfo?.meta.picUrl?.trim();
  if (meta != null && meta.isNotEmpty) return meta;
  return null;
}

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Icon(icon, size: 21, color: scheme.onPrimaryContainer),
      ),
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLowest.withValues(alpha: 0.96),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              SizedBox(width: 42, height: 42, child: cover),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
