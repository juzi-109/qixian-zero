import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/settings_store.dart';
import '../../shell/player_pull_scope.dart';
import '../../shell/player_transition.dart';
import '../player_controller.dart';
import '../zero_quick_mode.dart';
import 'immersive_album_art.dart';
import 'mini_lyrics_panel.dart';
import 'player_corner_action.dart';
import 'player_layout.dart';
import 'player_palette.dart';
import 'player_cover_actions_sheet.dart';
import 'spinning_cover_art.dart';
import 'track_change_switcher.dart';

const double _compactAlbumContentLift = 36;
const double _miniLyricsBottomInset = 20;

class AlbumPage extends ConsumerWidget {
  const AlbumPage({
    super.key,
    this.wide = false,
    this.immersive = false,
    this.onOpenLyrics,
    this.cornerPadding = 0,
  });

  final bool wide;
  final bool immersive;
  final VoidCallback? onOpenLyrics;

  /// Right inset for the bottom corner action so it lines up with the lyrics
  /// page's translation toggle.
  final double cornerPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(
      playerControllerProvider.select(
        (state) => (
          track: state.track,
          miniLyricsReady: !state.lyricLoading && !state.lyrics.isEmpty,
        ),
      ),
    );
    final miniLyricsEnabled = ref.watch(
      settingsProvider.select((settings) => settings.showMiniLyrics),
    );
    final square = ref.watch(
      settingsProvider.select((settings) => settings.squareAlbumCoverEnabled),
    );
    final quickMode = ref.watch(zeroQuickModeProvider);
    final track = player.track;
    // Reserve the mini-lyric space before loading finishes. Otherwise its
    // arrival moves the real cover 36dp away from the captured flight endpoint.
    final reserveMiniLyrics =
        !wide && onOpenLyrics != null && miniLyricsEnabled;
    final showMiniLyrics = reserveMiniLyrics && player.miniLyricsReady;

    return LayoutBuilder(
      builder: (context, constraints) {
        final coverScale = square ? 1.12 : 1.0;
        final maxCoverSize = (wide ? 400.0 : 360.0) * coverScale;
        final coverSize = math.min(
          maxCoverSize,
          math.min(
                constraints.maxWidth * (wide ? 0.88 : 0.86),
                constraints.maxHeight * (wide ? 0.68 : 0.62),
              ) *
              coverScale,
        );
        final resolvedCoverSize = coverSize
            .clamp(160.0, maxCoverSize)
            .toDouble();
        final metadataKey = track == null
            ? 'album-metadata:loading'
            : 'album-metadata:${track.id}:${track.album}';
        final immersiveHeight = math.min(
          constraints.maxWidth,
          math.max(0.0, constraints.maxHeight - 132),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Transform.translate(
                offset: Offset(
                  0,
                  immersive
                      ? -24
                      : reserveMiniLyrics
                      ? -_compactAlbumContentLift
                      : 0,
                ),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: EdgeInsets.symmetric(vertical: wide ? 8 : 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: immersive
                            ? constraints.maxWidth
                            : resolvedCoverSize,
                        height: immersive ? immersiveHeight : resolvedCoverSize,
                        // The tap recognizer coexists with the parent's vertical
                        // pull recognizer, so dragging still dismisses the page.
                        child: PlayerPullHandle(
                          child: Semantics(
                            button: track != null,
                            label: '打开当前歌曲菜单',
                            child: GestureDetector(
                              key: const ValueKey('player-cover-menu-button'),
                              behavior: HitTestBehavior.opaque,
                              onTap: track == null
                                  ? null
                                  : () => unawaited(
                                      showPlayerCoverActionsSheet(
                                        context,
                                        ref,
                                        track: track,
                                        wide: wide,
                                      ),
                                    ),
                              child: immersive && track != null
                                  ? ImmersiveAlbumCover(track: track)
                                  : PlayerCoverAnchor(
                                      expanded: true,
                                      child: track == null
                                          ? _LoadingAlbumArtwork(
                                              size: resolvedCoverSize,
                                            )
                                          : SpinningCoverArt(
                                              track: track,
                                              size: resolvedCoverSize,
                                              placeholder: ColoredBox(
                                                color: Colors.white.withValues(
                                                  alpha: 0.34,
                                                ),
                                                child: Center(
                                                  child: Icon(
                                                    Icons.album_rounded,
                                                    size: 56,
                                                    color: playerMuted(context),
                                                  ),
                                                ),
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.16),
                                                  blurRadius: 28,
                                                  offset: const Offset(0, 18),
                                                ),
                                              ],
                                            ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: wide ? 18 : 22),
                      TrackChangeSwitcher(
                        transitionKey: metadataKey,
                        incomingOffset: const Offset(0.12, 0),
                        child: track == null
                            ? const SizedBox(height: 24)
                            : _AlbumMetadata(track: track),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (showMiniLyrics)
              Positioned(
                left: immersive
                    ? playerCompactOuterInset + playerContentInset
                    : 0,
                bottom: _miniLyricsBottomInset,
                // Leave room on the right for the corner pill so the two never
                // overlap.
                width: math.min(
                  320.0,
                  math.max(
                    140.0,
                    constraints.maxWidth -
                        (immersive
                            ? playerCompactOuterInset + playerContentInset
                            : 0) -
                        106,
                  ),
                ),
                child: MiniLyricsPanel(onOpenLyrics: onOpenLyrics!),
              ),
            if (!wide)
              Positioned(
                right: cornerPadding,
                bottom: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Quick mode stacks the cover-shape switch directly above
                    // the immersive pill, sharing one right-hand column.
                    if (quickMode) ...[
                      PlayerCornerAction(
                        key: const ValueKey('player-cover-shape'),
                        icon: square
                            ? Icons.circle_outlined
                            : Icons.crop_square_rounded,
                        label: square ? '圆形封面' : '方形封面',
                        tooltip: square ? '切换为圆形封面' : '切换为方形封面',
                        active: square,
                        onTap: () => unawaited(
                          ref
                              .read(settingsProvider.notifier)
                              .setSquareAlbumCoverEnabled(!square),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    PlayerCornerAction(
                      icon: Icons.panorama_rounded,
                      label: immersive ? '退出沉浸' : '沉浸播放',
                      tooltip: immersive ? '退出沉浸式播放效果' : '开启沉浸式播放效果',
                      active: immersive,
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .setImmersivePlayerEnabled(!immersive),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LoadingAlbumArtwork extends ConsumerWidget {
  const _LoadingAlbumArtwork({required this.size});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final square = ref.watch(
      settingsProvider.select((settings) => settings.squareAlbumCoverEnabled),
    );
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        shape: square ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: square
            ? BorderRadius.circular(size * kSquareCoverRadiusFactor)
            : null,
      ),
      alignment: Alignment.center,
      child: CircularProgressIndicator(
        color: playerInk(context),
        strokeWidth: 3,
      ),
    );
  }
}

class _AlbumMetadata extends StatelessWidget {
  const _AlbumMetadata({required this.track});

  final PlayerTrack track;

  @override
  Widget build(BuildContext context) {
    final album = track.album.trim().isEmpty ? '未知专辑' : track.album.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          album,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: playerMuted(context).withValues(alpha: 0.78),
            fontSize: 15,
            fontWeight: FontWeight.w500,
            height: 1.15,
          ),
        ),
      ],
    );
  }
}
