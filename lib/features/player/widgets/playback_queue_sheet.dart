import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../core/services/tagger.dart';
import '../../../core/ui/cover_image_source.dart';
import '../../../core/ui/app_sheet.dart';
import '../../../theme/app_motion.dart';
import '../../downloads/download_history_store.dart';
import '../player_controller.dart';
import '../zero_quick_mode.dart';
import 'player_corner_action.dart';
import 'player_palette.dart';
import 'player_quality_sheet.dart';
import 'track_change_switcher.dart';

const _queueEntryHeight = 66.0;
const _queueEntrySpacing = 6.0;
const _queueEntryRadius = 18.0;
const _queueItemExtent = _queueEntryHeight + _queueEntrySpacing;
const _queueListTopPadding = 12.0;
const _queuePageTopPadding = 28.0;

class PlaybackQueueButton extends StatelessWidget {
  const PlaybackQueueButton({
    super.key,
    this.color,
    required this.count,
    required this.enabled,
    required this.onPressed,
  });

  final int count;
  final Color? color;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? (this.color ?? playerInk(context))
        : playerMuted(context);
    return IconButton(
      tooltip: count > 0 ? '播放列表，共 $count 首' : '播放列表',
      onPressed: enabled ? onPressed : null,
      style: IconButton.styleFrom(fixedSize: const Size.square(48)),
      icon: ExcludeSemantics(
        child: SizedBox.square(
          dimension: 30,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Align(
                alignment: Alignment.center,
                child: Icon(Icons.queue_music_rounded, color: color, size: 27),
              ),
              if (enabled && count > 0)
                Positioned(
                  top: -3,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 16,
                      minHeight: 16,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: playerSurface(context).withValues(alpha: 0.92),
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      count > 99 ? '99+' : '$count',
                      style: TextStyle(
                        color: playerSurface(context),
                        fontSize: 8.5,
                        fontWeight: FontWeight.w600,
                        height: 1,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showPlaybackQueueSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    detents: const [0.72, 0.92],
    maxHeight: 1000,
    floating: false,
    builder: (_) => const _PlaybackQueueSheet(),
  );
}

/// A one-shot "reveal the current row" request shared by the pager's recycled
/// queue pages. The launcher raises [request]; the first queue page to lay out
/// consumes it by raising [consumed] to the same value. Because the flag lives
/// in this object rather than in each page, swiping new physical pages into
/// view never repeats the jump to a deep row — which made page swipes stutter
/// after a launcher jump.
class QueueLocateRequest {
  int request = 0;
  int consumed = 0;

  /// Offset the last reveal settled on. Recycled queue pages start here so a
  /// swipe back still shows the current song without another post-frame jump.
  double? locatedOffset;

  bool get pending => consumed < request;
}

/// Queue page embedded in the player's three-page loop. The original bottom
/// sheet keeps its own swipe-to-remove behavior; this page shows the animated
/// playing bars on the current row and a "locate" pill at the bottom.
class PlaybackQueuePage extends ConsumerStatefulWidget {
  @visibleForTesting
  static int debugLocateCalls = 0;

  const PlaybackQueuePage({
    super.key,
    this.horizontalPadding = 10,
    required this.locate,
    this.deferLocate = false,
  });

  /// Left/right inset of the bottom action row. The player passes the same
  /// value used by the lyrics translation toggle so both pills share one
  /// coordinate.
  final double horizontalPadding;

  /// Shared, one-shot reveal request. Consumed at most once across all the
  /// recycled queue pages so swiping the pager never re-runs the jump.
  final QueueLocateRequest locate;

  /// Avoid jumping a deep list in the same frames as the horizontal pager
  /// animation. The player clears this as soon as the pager settles.
  final bool deferLocate;

  @override
  ConsumerState<PlaybackQueuePage> createState() => _PlaybackQueuePageState();
}

class _PlaybackQueuePageState extends ConsumerState<PlaybackQueuePage> {
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(
      initialScrollOffset: widget.locate.locatedOffset ?? 0,
    );
    _maybeLocate();
  }

  @override
  void didUpdateWidget(covariant PlaybackQueuePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeLocate();
  }

  void _maybeLocate() {
    final locate = widget.locate;
    if (!locate.pending || widget.deferLocate) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Another recycled page may have consumed the same request between
      // scheduling and this callback; only the first one jumps.
      if (!locate.pending) return;
      final state = ref.read(playerControllerProvider);
      if (_locateCurrent(state.queueIndex, state.queue.length)) {
        locate.consumed = locate.request;
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _locateCurrent(int index, int count) {
    if (index < 0 || index >= count || !_scrollController.hasClients) {
      return false;
    }
    final position = _scrollController.position;
    // Rows have a fixed extent, so the target offset is exact even if the row
    // has not been built yet.
    final center =
        _queuePageTopPadding + index * _queueItemExtent + _queueEntryHeight / 2;
    final offset = (center - position.viewportDimension / 2)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    PlaybackQueuePage.debugLocateCalls++;
    widget.locate.locatedOffset = offset;
    if ((offset - position.pixels).abs() < 0.5) return true;
    // This is a programmatic locate, often requested by the launcher while
    // the PageView is already animating. Jump instead of starting a competing
    // scroll animation; finger-driven list scrolling remains untouched.
    _scrollController.jumpTo(offset);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(
      playerControllerProvider.select(
        (state) => (
          queue: state.queue,
          queueIndex: state.queueIndex,
          track: state.track,
          playing: state.playing,
          loading: state.loading,
          playbackMode: state.playbackMode,
        ),
      ),
    );
    final controller = ref.read(playerControllerProvider.notifier);
    final quickMode = ref.watch(zeroQuickModeProvider);
    final showLocate = vm.queue.length > 1 && vm.queueIndex >= 0;
    // In zero mode the queue row gets a "switch quality" pill to the left of
    // "locate current". Local tracks, loading state and single-quality tracks
    // have nothing to switch, so the pill stays hidden.
    final canSwitchQuality = vm.track != null &&
        !vm.track!.isLocal &&
        !vm.loading &&
        availablePlaybackQualityOptions(vm.track!).length > 1;
    final showQuality = quickMode && canSwitchQuality;
    // Immersive page: no card, no border, no tinted background, and no header
    // line — it melts into the album backdrop like the cover and lyrics pages.
    // Only a transparent list remains, so nothing breaks the immersion.
    return Column(
      children: [
        Expanded(
          child: vm.queue.isNotEmpty
              ? ListView.separated(
                  key: const ValueKey('player-loop-queue-list'),
                  controller: _scrollController,
                  padding: EdgeInsets.fromLTRB(
                    10,
                    _queuePageTopPadding,
                    10,
                    // Leave room for the floating quick pill when it is shown.
                    16,
                  ),
                  itemCount: vm.queue.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: _queueEntrySpacing),
                  itemBuilder: (context, index) {
                    final entry = vm.queue[index];
                    final active = index == vm.queueIndex;
                    return SizedBox(
                      height: _queueEntryHeight,
                      child: _PlaybackQueueEntryTile(
                        entry: entry,
                        active: active,
                        playing: active && vm.playing,
                        currentTrack: active ? vm.track : null,
                        onTap: () => controller.playQueueItem(index),
                        // The current row shows the animated playing bars, so
                        // it has no remove button (same as the original queue).
                        onRemove: active
                            ? null
                            : () => controller.removeQueueEntry(entry),
                        immersive: true,
                      ),
                    );
                  },
                )
              : vm.track == null
              ? const _PlaybackQueueEmpty()
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    10,
                    _queuePageTopPadding,
                    10,
                    // Leave room for the floating quick pill when it is shown.
                    16,
                  ),
                  children: [
                    SizedBox(
                      height: _queueEntryHeight,
                      child: _PlaybackQueueCurrentTrackTile(
                        track: vm.track!,
                        playing: vm.playing,
                        immersive: true,
                      ),
                    ),
                  ],
                ),
        ),
        if (showLocate || showQuality)
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.horizontalPadding,
              4,
              widget.horizontalPadding,
              10,
            ),
            // "Switch quality" sits on the same row to the left of "locate
            // current". Both are inline pills, so the list keeps its height and
            // no floating element covers a queue row.
            child: Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showQuality)
                    PlayerCornerAction(
                      key: const ValueKey('player-queue-switch-quality'),
                      icon: Icons.graphic_eq_rounded,
                      label: '切换音质',
                      tooltip: '切换播放音质',
                      onTap: () => unawaited(
                        showPlaybackQualityDialog(
                          context,
                          ref,
                          track: vm.track!,
                        ),
                      ),
                    ),
                  if (showQuality && showLocate)
                    const SizedBox(width: 8),
                  if (showLocate)
                    PlayerCornerAction(
                      icon: Icons.my_location_rounded,
                      label: '定位当前',
                      tooltip: '定位到当前播放歌曲',
                      onTap: () =>
                          _locateCurrent(vm.queueIndex, vm.queue.length),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PlaybackQueueSheet extends ConsumerWidget {
  const _PlaybackQueueSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.watch(
      playerControllerProvider.select(
        (state) => (
          queue: state.queue,
          queueIndex: state.queueIndex,
          track: state.track,
          playing: state.playing,
          loading: state.loading,
          mode: state.playbackMode,
        ),
      ),
    );
    final controller = ref.read(playerControllerProvider.notifier);
    final track = vm.track;
    final count = vm.queue.isNotEmpty
        ? vm.queue.length
        : (track == null ? 0 : 1);
    final currentPosition = vm.queueIndex >= 0 && vm.queueIndex < count
        ? vm.queueIndex + 1
        : (vm.queue.isEmpty && track != null ? 1 : null);
    final countLabel = currentPosition == null
        ? '$count 首'
        : '$currentPosition / $count 首';
    return AppSheetLayout(
      title: '播放列表',
      subtitle: '$countLabel · ${vm.mode.label}${count > 0 ? ' · 左滑可移除' : ''}',
      body: vm.queue.isNotEmpty
          ? _PlaybackQueueList(
              queue: vm.queue,
              queueIndex: vm.queueIndex,
              track: track,
              playing: vm.playing,
              loading: vm.loading,
              onSelect: controller.playQueueItem,
              onRemove: controller.removeQueueEntry,
            )
          : track == null
          ? const _PlaybackQueueEmpty()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                _PlaybackQueueSwipeRow(
                  key: ValueKey(track.id),
                  onRemove: vm.loading
                      ? null
                      : () => controller.removeStandaloneTrack(track.id),
                  child: _PlaybackQueueCurrentTrackTile(
                    track: track,
                    playing: vm.playing,
                  ),
                ),
              ],
            ),
    );
  }
}

class _PlaybackQueueList extends StatefulWidget {
  const _PlaybackQueueList({
    required this.queue,
    required this.queueIndex,
    required this.track,
    required this.playing,
    required this.loading,
    required this.onSelect,
    required this.onRemove,
  });

  final List<DownloadHistoryEntry> queue;
  final int queueIndex;
  final PlayerTrack? track;
  final bool playing;
  final bool loading;
  final ValueChanged<int> onSelect;
  final ValueChanged<DownloadHistoryEntry> onRemove;

  @override
  State<_PlaybackQueueList> createState() => _PlaybackQueueListState();
}

class _PlaybackQueueListState extends State<_PlaybackQueueList> {
  ScrollController? _scrollController;
  bool _ownsController = false;

  @override
  void dispose() {
    if (_ownsController) _scrollController?.dispose();
    super.dispose();
  }

  double _initialScrollOffset(double viewportHeight) {
    final currentIndex =
        widget.queueIndex >= 0 && widget.queueIndex < widget.queue.length
        ? widget.queueIndex
        : 0;
    final currentItemCenter =
        _queueListTopPadding +
        currentIndex * _queueItemExtent +
        _queueEntryHeight / 2;
    return math.max(0, currentItemCenter - viewportHeight / 2);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_scrollController == null) {
          final inherited = PrimaryScrollController.maybeOf(context);
          _ownsController = inherited == null;
          _scrollController = inherited ?? ScrollController();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final controller = _scrollController;
            if (!mounted || controller == null || !controller.hasClients) {
              return;
            }
            controller.jumpTo(
              _initialScrollOffset(
                constraints.maxHeight,
              ).clamp(0.0, controller.position.maxScrollExtent),
            );
          });
        }
        return SlidableAutoCloseBehavior(
          child: ListView.builder(
            key: const ValueKey('playback-queue-list'),
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(
              14,
              _queueListTopPadding,
              14,
              18,
            ),
            itemCount: widget.queue.length,
            itemExtent: _queueItemExtent,
            findChildIndexCallback: (key) {
              final entry = (key as ValueKey<DownloadHistoryEntry>).value;
              final index = widget.queue.indexOf(entry);
              return index < 0 ? null : index;
            },
            itemBuilder: (context, index) {
              final entry = widget.queue[index];
              final active = index == widget.queueIndex;
              return Padding(
                key: ValueKey(entry),
                padding: const EdgeInsets.only(bottom: _queueEntrySpacing),
                child: _PlaybackQueueSwipeRow(
                  onRemove: active && widget.loading
                      ? null
                      : () => widget.onRemove(entry),
                  child: _PlaybackQueueEntryTile(
                    key: ValueKey('playback-queue-entry-$index'),
                    entry: entry,
                    active: active,
                    playing: active && widget.playing,
                    currentTrack: active ? widget.track : null,
                    onTap: () => widget.onSelect(index),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _PlaybackQueueSwipeRow extends StatelessWidget {
  const _PlaybackQueueSwipeRow({super.key, this.onRemove, required this.child});

  final VoidCallback? onRemove;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onRemove = this.onRemove;
    if (onRemove == null) return child;
    final scheme = prism.Theme.of(context).colorScheme;
    return Semantics(
      customSemanticsActions: {
        const CustomSemanticsAction(label: '从播放列表移除'): onRemove,
      },
      child: ClipRSuperellipse(
        borderRadius: const BorderRadius.all(
          Radius.circular(_queueEntryRadius),
        ),
        child: Slidable(
          groupTag: 'playback-queue',
          endActionPane: ActionPane(
            motion: const BehindMotion(),
            extentRatio: 0.26,
            children: [
              SlidableAction(
                onPressed: (_) => onRemove(),
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
                icon: Icons.remove_circle_outline_rounded,
                label: '移除',
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Title + subtitle column for a queue entry, shared by the plain tile and the
/// immersive track-change switcher so both render identically.
class _QueueEntryText extends StatelessWidget {
  const _QueueEntryText({
    required this.title,
    required this.subtitle,
    required this.active,
    required this.immersive,
    this.ink,
    this.muted,
  });

  final String title;
  final String subtitle;
  final bool active;
  final bool immersive;
  final Color? ink;
  final Color? muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: immersive
                ? (ink ?? playerInk(context)).withValues(
                    alpha: active ? 1 : 0.72,
                  )
                : active
                ? prism.Theme.of(context).colorScheme.onSurface
                : prism.Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.86),
            fontSize: 14.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: immersive
                ? (muted ?? playerMuted(context))
                : prism.Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}

class _PlaybackQueueEntryTile extends StatelessWidget {
  const _PlaybackQueueEntryTile({
    super.key,
    required this.entry,
    required this.active,
    required this.playing,
    required this.currentTrack,
    required this.onTap,
    this.onRemove,
    this.immersive = false,
  });

  final DownloadHistoryEntry entry;
  final bool active;
  final bool playing;
  final PlayerTrack? currentTrack;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  /// True for the immersive in-page queue (loop player); false keeps the
  /// original card look used by the bottom sheet.
  final bool immersive;

  @override
  Widget build(BuildContext context) {
    final title = active ? currentTrack?.title ?? entry.name : entry.name;
    final artist = active ? currentTrack?.artist ?? entry.singer : entry.singer;
    final album = active
        ? currentTrack?.album ?? entry.albumName
        : entry.albumName;
    final subtitle = [
      artist.trim().isEmpty ? '未知歌手' : artist.trim(),
      if (album.trim().isNotEmpty) album.trim(),
    ].join(' · ');

    final ink = immersive ? playerInk(context) : null;
    final muted = immersive ? playerMuted(context) : null;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      child: Row(
        children: [
          _QueueArtwork(
            path: entry.savedPath,
            url: entry.picUrl,
            bytes: active ? currentTrack?.coverBytes : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            // The immersive in-page queue shares the same "switching" language
            // as the cover/lyrics pages: when the current track changes, its
            // title slides in instead of snapping. The original sheet keeps its
            // untouched look (immersive == false).
            child: immersive
                ? TrackChangeSwitcher(
                    transitionKey: '$title:$subtitle',
                    incomingOffset: const Offset(0.12, 0),
                    alignment: Alignment.centerLeft,
                    duration: AppMotion.short,
                    child: _QueueEntryText(
                      title: title,
                      subtitle: subtitle,
                      active: active,
                      ink: ink,
                      muted: muted,
                      immersive: immersive,
                    ),
                  )
                : _QueueEntryText(
                    title: title,
                    subtitle: subtitle,
                    active: active,
                    ink: ink,
                    muted: muted,
                    immersive: immersive,
                  ),
          ),
          const SizedBox(width: 4),
          if (onRemove != null)
            IconButton(
              tooltip: '从播放列表移除',
              onPressed: onRemove,
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.remove_circle_outline_rounded,
                color: immersive
                    ? (muted ?? playerMuted(context))
                    : prism.Theme.of(context).colorScheme.onSurfaceVariant,
                size: 22,
              ),
            )
          else if (active)
            _PlaybackStateIcon(
              playing: playing,
              color: immersive ? playerInk(context) : null,
            )
          else
            Text(
              entry.qualityCode.toUpperCase(),
              style: TextStyle(
                color: prism.Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant.withValues(alpha: 0.78),
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );

    if (immersive) {
      // Fully transparent, borderless row that melts into the immersive
      // album backdrop. Only spacing + the active title's brightness mark the
      // current track — no card, no divider, no tinted background.
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(_queueEntryRadius),
          child: row,
        ),
      );
    }

    return prism.Card(
      radius: _queueEntryRadius,
      isSelected: active,
      onPressed: onTap,
      child: row,
    );
  }
}

/// Title + subtitle column for the standalone current-track tile, shared by
/// the plain tile and the immersive track-change switcher.
class _QueueCurrentText extends StatelessWidget {
  const _QueueCurrentText({
    required this.title,
    required this.subtitle,
    required this.immersive,
    this.ink,
    this.muted,
  });

  final String title;
  final String subtitle;
  final bool immersive;
  final Color? ink;
  final Color? muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: immersive
                ? (ink ?? playerInk(context))
                : prism.Theme.of(context).colorScheme.onSurface,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: immersive
                ? (muted ?? playerMuted(context))
                : prism.Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _PlaybackQueueCurrentTrackTile extends StatelessWidget {
  const _PlaybackQueueCurrentTrackTile({
    required this.track,
    required this.playing,
    this.immersive = false,
  });

  final PlayerTrack track;
  final bool playing;
  final bool immersive;

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      track.artist,
      if (track.album.trim().isNotEmpty) track.album.trim(),
    ].join(' · ');
    final ink = immersive ? playerInk(context) : null;
    final muted = immersive ? playerMuted(context) : null;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      child: Row(
        children: [
          _QueueArtwork(
            path: track.localPath,
            url: track.coverUrl,
            bytes: track.coverBytes,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: immersive
                ? TrackChangeSwitcher(
                    transitionKey: '${track.title}:$subtitle',
                    incomingOffset: const Offset(0.12, 0),
                    alignment: Alignment.centerLeft,
                    duration: AppMotion.short,
                    child: _QueueCurrentText(
                      title: track.title,
                      subtitle: subtitle,
                      immersive: immersive,
                      ink: ink,
                      muted: muted,
                    ),
                  )
                : _QueueCurrentText(
                    title: track.title,
                    subtitle: subtitle,
                    immersive: immersive,
                    ink: ink,
                    muted: muted,
                  ),
          ),
          _PlaybackStateIcon(
            playing: playing,
            color: immersive ? playerInk(context) : null,
          ),
        ],
      ),
    );

    if (immersive) return row;
    return prism.Card(radius: _queueEntryRadius, inert: true, child: row);
  }
}

class _PlaybackStateIcon extends StatefulWidget {
  const _PlaybackStateIcon({required this.playing, this.color});

  final bool playing;

  /// Immersive pages pass the player ink so the bars read on the album
  /// backdrop; the bottom sheet leaves it null and uses the surface colour.
  final Color? color;

  @override
  State<_PlaybackStateIcon> createState() => _PlaybackStateIconState();
}

class _PlaybackStateIconState extends State<_PlaybackStateIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _PlaybackStateIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing != oldWidget.playing) _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.playing && !_animationsDisabled) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.color ?? prism.Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: 24,
      child: AnimatedSwitcher(
        duration: _animationsDisabled ? Duration.zero : AppMotion.short,
        child: widget.playing
            ? _AnimatedPlayingBars(
                key: const ValueKey('playing-bars'),
                animation: _controller,
                animate: !_animationsDisabled,
                color: tint,
              )
            : Icon(
                Icons.play_arrow_rounded,
                key: ValueKey('play-arrow'),
                color: tint,
                size: 24,
              ),
      ),
    );
  }
}

class _AnimatedPlayingBars extends AnimatedWidget {
  const _AnimatedPlayingBars({
    super.key,
    required Animation<double> animation,
    required this.animate,
    required this.color,
  }) : super(listenable: animation);

  final bool animate;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = (listenable as Animation<double>).value;
    const barHeights = [12.0, 19.0, 15.0, 20.0, 11.0];

    return RepaintBoundary(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(barHeights.length, (index) {
          final wave = animate
              ? (math.sin((progress * math.pi * 2) + (index * 1.18)) + 1) / 2
              : 0.55;
          final scaleY = 0.32 + (wave * 0.68);
          return Padding(
            padding: EdgeInsets.only(
              right: index == barHeights.length - 1 ? 0 : 1.5,
            ),
            child: Transform.scale(
              alignment: Alignment.bottomCenter,
              scaleY: scaleY,
              child: Container(
                width: 2.6,
                height: barHeights[index],
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _QueueArtwork extends StatefulWidget {
  const _QueueArtwork({this.path, this.url, this.bytes});

  final String? path;
  final String? url;
  final Uint8List? bytes;

  @override
  State<_QueueArtwork> createState() => _QueueArtworkState();
}

class _QueueArtworkState extends State<_QueueArtwork> {
  // Process-wide LRU of embedded artwork reads plus inflight de-dup. Static
  // on purpose: the cache must survive sheet rebuilds and there must be
  // exactly one copy in the app.
  static const _maxArtworkCacheEntries = 36;
  static final Map<String, Uint8List?> _artworkCache = {};
  static final Map<String, Future<Uint8List?>> _inflightArtworkReads = {};

  Uint8List? _embeddedBytes;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _rememberDirectArtwork();
    _resolveEmbeddedArtwork();
  }

  @override
  void didUpdateWidget(covariant _QueueArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    _rememberDirectArtwork();
    if (_hasBytes(widget.bytes)) {
      _loadGeneration++;
      _embeddedBytes = null;
      return;
    }
    if (widget.path != oldWidget.path || _hasBytes(oldWidget.bytes)) {
      _resolveEmbeddedArtwork();
    }
  }

  void _rememberDirectArtwork() {
    final path = _normalizedPath(widget.path);
    final bytes = widget.bytes;
    if (path == null || !_hasBytes(bytes)) return;
    _cacheArtwork(path, bytes);
  }

  void _resolveEmbeddedArtwork() {
    final generation = ++_loadGeneration;
    final path = _normalizedPath(widget.path);
    if (_hasBytes(widget.bytes) || path == null) {
      _embeddedBytes = null;
      return;
    }

    if (_artworkCache.containsKey(path)) {
      final cached = _artworkCache.remove(path);
      _artworkCache[path] = cached;
      _embeddedBytes = cached;
      return;
    }

    _embeddedBytes = null;
    unawaited(
      _loadArtwork(path).then((bytes) {
        if (!mounted ||
            generation != _loadGeneration ||
            path != _normalizedPath(widget.path) ||
            _hasBytes(widget.bytes)) {
          return;
        }
        setState(() => _embeddedBytes = bytes);
      }),
    );
  }

  static Future<Uint8List?> _loadArtwork(String path) {
    if (_artworkCache.containsKey(path)) {
      final cached = _artworkCache.remove(path);
      _artworkCache[path] = cached;
      return Future<Uint8List?>.value(cached);
    }
    final inflight = _inflightArtworkReads[path];
    if (inflight != null) return inflight;

    final future = _readArtwork(path);
    _inflightArtworkReads[path] = future;
    unawaited(
      future
          .then((bytes) {
            _cacheArtwork(path, bytes);
          })
          .whenComplete(() {
            _inflightArtworkReads.remove(path);
          }),
    );
    return future;
  }

  static Future<Uint8List?> _readArtwork(String path) async {
    try {
      final bytes = (await Tagger.readEmbeddedTags(
        path,
        includeLyrics: false,
      ))?.artworkBytes;
      return _hasBytes(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  static void _cacheArtwork(String path, Uint8List? bytes) {
    _artworkCache.remove(path);
    _artworkCache[path] = bytes;
    while (_artworkCache.length > _maxArtworkCacheEntries) {
      _artworkCache.remove(_artworkCache.keys.first);
    }
  }

  static String? _normalizedPath(String? path) {
    final trimmed = path?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static bool _hasBytes(Uint8List? bytes) => bytes != null && bytes.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      key: const ValueKey('queue-artwork-placeholder'),
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: prism.Theme.of(
          context,
        ).colorScheme.onSurface.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(13),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.music_note_rounded,
        color: prism.Theme.of(
          context,
        ).colorScheme.onSurface.withValues(alpha: 0.42),
        size: 22,
      ),
    );
    final resolvedBytes = _hasBytes(widget.bytes)
        ? widget.bytes
        : _embeddedBytes;
    final Widget artwork;
    if (_hasBytes(resolvedBytes)) {
      artwork = ClipRRect(
        key: ValueKey(
          'queue-artwork-memory:${_normalizedPath(widget.path) ?? identityHashCode(resolvedBytes)}',
        ),
        borderRadius: BorderRadius.circular(13),
        child: Image.memory(
          resolvedBytes!,
          width: 50,
          height: 50,
          fit: BoxFit.cover,
          cacheWidth: 150,
          cacheHeight: 150,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholder,
        ),
      );
    } else {
      final normalized = CoverImageSource.normalizeUrl(widget.url, size: 180);
      artwork = normalized == null || normalized.isEmpty
          ? placeholder
          : ClipRRect(
              key: ValueKey('queue-artwork-network:$normalized'),
              borderRadius: BorderRadius.circular(13),
              child: CachedNetworkImage(
                imageUrl: normalized,
                httpHeaders: CoverImageSource.headersFor(normalized),
                width: 50,
                height: 50,
                fit: BoxFit.cover,
                memCacheWidth: 150,
                memCacheHeight: 150,
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
            );
    }
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.short,
      switchInCurve: AppMotion.emphasizedDecelerate,
      switchOutCurve: AppMotion.emphasizedAccelerate,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: artwork,
    );
  }
}

class _PlaybackQueueEmpty extends StatelessWidget {
  const _PlaybackQueueEmpty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '当前没有可显示的播放列表',
        style: TextStyle(
          color: prism.Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
