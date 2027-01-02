import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/app_toast.dart';
import '../../../theme/app_motion.dart';
import '../player_controller.dart';
import '../zero_quick_mode.dart';
import 'playback_queue_sheet.dart';
import 'player_palette.dart';
import 'player_layout.dart';
import 'player_control_color.dart';
import 'player_quality_sheet.dart';
import '../../playlists/widgets/playlist_picker_dialog.dart';
import 'player_slider_thumb_shape.dart';
import '../../search/widgets/quality_picker_sheet.dart';

/// Height of the floating brand word above the progress-time row.
const double kPlayerZeroBrandHeight = 21;

class TransportBar extends ConsumerStatefulWidget {
  const TransportBar({super.key});

  @override
  ConsumerState<TransportBar> createState() => _TransportBarState();
}

class _TransportBarState extends ConsumerState<TransportBar> {
  /// Tapping either progress label nudges the position; this is the amount.
  static const Duration _nudgeStep = Duration(seconds: 5);

  /// Lift of the floating brand word. Its size lives in
  /// [kPlayerZeroBrandHeight] so the button itself can read it too.
  static const Offset _zeroBrandOffset = Offset(0, 0);

  /// How far the hint pill floats above the progress bar.
  static const double _hintPillLift = 24;

  /// 拖动和等待 seek 时保留目标进度，松手只提交一次。
  double? _dragMs;
  Object? _interactionToken;
  String? _trackId;

  /// One shared hint pill floating above the progress bar.
  ///
  /// Every quick tap reports itself through the same pill: the ±5s nudges show
  /// the resulting time, and the two page entries show what they open. Keeping
  /// it centred above the bar means the labels never move and both modes reuse
  /// the same spot.
  String? _hint;
  Timer? _hintTimer;

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  /// Quick-mode page switch: the pager lives in another subtree, so the jump
  /// travels through [playerPagerJumpProvider] and is consumed by player page.
  void _jumpTo(PlayerPagerPage page) {
    unawaited(HapticFeedback.lightImpact());
    ref.read(playerPagerJumpProvider.notifier).state = nextPlayerPagerJump(page);
  }

  void _showHint(String text) {
    _hintTimer?.cancel();
    setState(() => _hint = text);
    _hintTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  Future<void> _applySeek(PlayerController controller, double targetMs) async {
    final target = targetMs.round();
    _showHint(_formatDuration(Duration(milliseconds: target)));
    unawaited(HapticFeedback.lightImpact());
    await controller.seek(Duration(milliseconds: target));
  }

  void _showAddToPlaylist(WidgetRef ref) {
    final PlayerController player = ref.read(playerControllerProvider.notifier);
    final music = player.currentMusic;
    if (music == null) {
      showAppToast(context, '当前没有可添加的歌曲。');
      return;
    }
    // Same glass dialog as 下载 / 切换歌单 so the three quick actions match.
    unawaited(showAddMusicToPlaylistDialog(context, ref, music));
  }

  void _showPlaybackQuality(WidgetRef ref) {
    final PlayerState state = ref.read(playerControllerProvider);
    final PlayerController player =
        ref.read(playerControllerProvider.notifier);
    final track = state.track;
    final music = player.currentMusic;
    if (music == null || track == null) {
      showAppToast(context, '当前没有可切换音质的歌曲。');
      return;
    }
    if (track.isLocal) {
      showAppToast(context, '本地歌曲暂不支持切换音质。');
      return;
    }
    if (state.loading) {
      showAppToast(context, '正在加载歌曲，暂时无法切换音质。');
      return;
    }
    if (availablePlaybackQualityOptions(track).length <= 1) {
      showAppToast(context, '暂无其他播放音质。');
      return;
    }
    // Same glass dialog as the download picker: quality chips plus one confirm
    // action, only the title and button text differ.
    unawaited(showPlaybackQualityDialog(context, ref, track: track));
  }

  void _removeCurrentFromQueue(WidgetRef ref) {
    final PlayerState state = ref.read(playerControllerProvider);
    final PlayerController player =
        ref.read(playerControllerProvider.notifier);
    final queue = state.queue;
    final index = state.queueIndex;
    if (index < 0 || index >= queue.length) {
      showAppToast(context, '当前歌曲不在播放列表中。');
      return;
    }
    final entry = queue[index];
    final music = player.currentMusic;
    final matchesCurrent = entry.id.isNotEmpty &&
        (music == null ||
            entry.musicInfo?.id == music.id &&
                entry.sourceCode == music.source.code);
    if (!matchesCurrent) {
      showAppToast(context, '当前歌曲与列表条目不一致，未执行移除。');
      return;
    }
    unawaited(player.removeQueueEntry(entry));
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(
      playerControllerProvider.select(
        (s) => (
          position: s.position,
          duration: s.duration,
          playing: s.playing,
          loading: s.loading,
          buffering: s.buffering,
          ended: s.processingState == PlayerProcessingState.completed,
          hasTrack: s.track != null,
          trackId: s.track?.id,
          trackLocal: s.track?.isLocal ?? true,
          playbackMode: s.playbackMode,
          queueCount: s.queue.isEmpty
              ? (s.track == null ? 0 : 1)
              : s.queue.length,
        ),
      ),
    );
    if (_trackId != vm.trackId) {
      _trackId = vm.trackId;
      _dragMs = null;
      _interactionToken = null;
      _hintTimer?.cancel();
      _hint = null;
    }
    final quick = ref.watch(zeroQuickModeProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final maxMs = math.max(1, vm.duration.inMilliseconds);
    final shownMs = (_dragMs ?? vm.position.inMilliseconds.toDouble()).clamp(
      0.0,
      maxMs.toDouble(),
    );
    final canControl = vm.hasTrack && !vm.loading;
    final music = controller.currentMusic;
    final canTouchLibrary = canControl && music != null && !vm.trackLocal;
    return PlayerControlColor(
      builder: (context, ink) {
        final controlColor = canControl ? ink : ink.withValues(alpha: 0.22);
        final indicatorTextColor =
            ThemeData.estimateBrightnessForColor(ink) == Brightness.dark
            ? Colors.white
            : Colors.black;
        final elapsed = _formatDuration(
          Duration(milliseconds: shownMs.round()),
        );
        final total = _formatDuration(vm.duration);
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 2),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      trackShape: const RoundedRectSliderTrackShape(),
                      activeTrackColor: ink,
                      inactiveTrackColor: ink.withValues(alpha: 0.22),
                      thumbColor: ink,
                      overlayColor: ink.withValues(alpha: 0.10),
                      thumbShape: PlayerSliderThumbShape(
                        disableAnimations: MediaQuery.disableAnimationsOf(
                          context,
                        ),
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      showValueIndicator: ShowValueIndicator.onDrag,
                      valueIndicatorShape:
                          const RoundedRectSliderValueIndicatorShape(),
                      valueIndicatorColor: ink,
                      valueIndicatorTextStyle: TextStyle(
                        color: indicatorTextColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: SizedBox(
                      height: 28,
                      child: Slider(
                        key: ValueKey(vm.trackId),
                        padding: const EdgeInsets.symmetric(
                          horizontal: playerProgressTrackInset,
                        ),
                        value: shownMs,
                        max: maxMs.toDouble(),
                        label: _formatDuration(
                          Duration(milliseconds: shownMs.round()),
                        ),
                        semanticFormatterCallback: (value) => _formatDuration(
                          Duration(milliseconds: value.round()),
                        ),
                        onChangeStart: canControl
                            ? (value) => setState(() {
                                _interactionToken = Object();
                                _dragMs = value;
                              })
                            : null,
                        onChanged: canControl
                            ? (value) => setState(() => _dragMs = value)
                            : null,
                        onChangeEnd: canControl
                            ? (value) async {
                                final token = _interactionToken;
                                try {
                                  await controller.seek(
                                    Duration(milliseconds: value.round()),
                                  );
                                } finally {
                                  // 旧 seek 结束不能清掉换曲或后一次拖动的状态。
                                  if (mounted &&
                                      identical(_interactionToken, token)) {
                                    setState(() {
                                      _dragMs = null;
                                      _interactionToken = null;
                                    });
                                  }
                                }
                              }
                            : null,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: playerProgressTrackInset,
                    ),
                    // The brand word floats over the row instead of sitting inside
                    // it: the labels keep their original positions, and the button
                    // can be moved or resized on its own later.
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Row(
                          children: [
                            if (quick)
                              _QuickEntryPill(
                                text: '封面',
                                color: controlColor,
                                onTap: () {
                                  _showHint('封面');
                                  _jumpTo(PlayerPagerPage.cover);
                                },
                              )
                            else
                              _ProgressLabel(
                                text: elapsed,
                                color: playerMuted(context),
                                alignment: Alignment.centerLeft,
                                enabled: canControl && _dragMs == null,
                                onTap: () => unawaited(
                                  _applySeek(
                                    controller,
                                    (shownMs - _nudgeStep.inMilliseconds).clamp(
                                      0.0,
                                      maxMs.toDouble(),
                                    ),
                                  ),
                                ),
                              ),
                            if (quick) ...[
                              const SizedBox(width: 10),
                              _TimeRowAction(
                                iconWidget: (color) =>
                                    _AddToPlaylistIcon(color: color),
                                tooltip: '添加到歌单',
                                color: canTouchLibrary
                                    ? controlColor
                                    : controlColor.withValues(alpha: 0.35),
                                onTap: canTouchLibrary
                                    ? () => _showAddToPlaylist(ref)
                                    : null,
                              ),
                            ],
                            const Spacer(),
                            if (quick) ...[
                              _TimeRowAction(
                                icon: Icons.remove_circle_outline_rounded,
                                tooltip: '从播放列表移除',
                                color: canControl
                                    ? controlColor
                                    : controlColor.withValues(alpha: 0.35),
                                onTap: canControl
                                    ? () => _removeCurrentFromQueue(ref)
                                    : null,
                              ),
                              const SizedBox(width: 10),
                            ],
                            if (quick)
                              _QuickEntryPill(
                                text: '歌词',
                                color: controlColor,
                                onTap: () {
                                  _showHint('歌词');
                                  _jumpTo(PlayerPagerPage.lyrics);
                                },
                              )
                            else
                              _ProgressLabel(
                                text: total,
                                color: playerMuted(context),
                                alignment: Alignment.centerRight,
                                enabled: canControl && _dragMs == null,
                                onTap: () => unawaited(
                                  _applySeek(
                                    controller,
                                    (shownMs + _nudgeStep.inMilliseconds).clamp(
                                      0.0,
                                      maxMs.toDouble(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        // Floating layer: `Align` keeps it dead centre without
                        // reserving width between the two labels.
                        Align(
                          alignment: Alignment.center,
                          child: Transform.translate(
                            offset: _zeroBrandOffset,
                            child: _ZeroBrandButton(
                              color: playerMuted(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (quick)
                        _QuickAction(
                          icon: Icons.graphic_eq_rounded,
                          tooltip: '切换音质',
                          color: canTouchLibrary ? ink : controlColor,
                          onTap: () {
                            if (music == null || !canTouchLibrary) {
                              showAppToast(
                                context,
                                '本地歌曲暂不支持添加到歌单、下载或切换音质。',
                                type: AppToastType.warning,
                              );
                              return;
                            }
                            _showPlaybackQuality(ref);
                          },
                        )
                      else
                        _PlaybackModeButton(
                          color: ink,
                          mode: vm.playbackMode,
                          enabled: vm.hasTrack,
                          onPressed: controller.cyclePlaybackMode,
                        ),
                      IconButton(
                        tooltip: '上一首',
                        onPressed: canControl ? controller.playPrevious : null,
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          color: controlColor,
                          size: 38,
                        ),
                      ),
                      _PlayButton(
                        color: ink,
                        playing: vm.playing,
                        showSpinner: vm.loading || vm.buffering,
                        ended: vm.ended,
                        canControl: canControl,
                        controller: controller,
                      ),
                      IconButton(
                        tooltip: '下一首',
                        onPressed: canControl ? controller.playNext : null,
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: controlColor,
                          size: 38,
                        ),
                      ),
                      if (quick)
                        _QuickAction(
                          icon: AppQuickIcons.download,
                          tooltip: '下载',
                          color: canTouchLibrary ? ink : controlColor,
                          onTap: () {
                            if (music == null || !canTouchLibrary) {
                              showAppToast(
                                context,
                                '本地歌曲暂不支持添加到歌单、下载或切换音质。',
                                type: AppToastType.warning,
                              );
                              return;
                            }
                            // Download uses the app's download dialog (quality list
                            // → 下载), the same one the songs and playlist rows
                            // open, rather than the floating cover-menu sheet.
                            unawaited(showQualityPickerSheet(context, music));
                          },
                        )
                      else
                        PlaybackQueueButton(
                          color: ink,
                          count: vm.queueCount,
                          enabled: vm.hasTrack,
                          onPressed: () => showPlaybackQueueSheet(context),
                        ),
                    ],
                  ),
                ],
              ),
              if (_hint != null)
                Positioned(
                  top: -_hintPillLift,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: _HintPill(
                      text: _hint!,
                      background: ink,
                      foreground: indicatorTextColor,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _formatDuration(Duration value) {
    final safe = value.isNegative ? Duration.zero : value;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }
}

/// Icons shared by the quick actions so the two rows stay visually paired.
abstract final class AppQuickIcons {
  static const IconData download = Icons.download_rounded;
}

/// The brand word sitting between the two progress labels.
///
/// It keeps its exact centre because both neighbours are separated by equal
/// flexible gaps, so showing it never moves the labels, and it sits right
/// above the play triangle without occupying any layout of its own.
class _ZeroBrandButton extends ConsumerWidget {
  const _ZeroBrandButton({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quick = ref.watch(zeroQuickModeProvider);
    // The visual is text only (no fill, no border) so it blends into the
    // background, but the hit area is an explicit rounded capsule that wraps
    // the word. We must NOT use a full-width `Center`/`SizedBox` here: inside
    // the row Stack that expands to the whole line and swallows the time
    // labels' taps. `MaterialType.transparency` keeps the capsule invisible
    // while `InkWell` still gives a rounded press feedback and a precise
    // capsule-shaped hit region.
    return Semantics(
      button: true,
      label: quick ? '退出快捷操作' : '快捷操作',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kPlayerZeroBrandHeight),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('player-zero-brand'),
            borderRadius: BorderRadius.circular(999),
            splashColor: color.withValues(alpha: 0.10),
            highlightColor: color.withValues(alpha: 0.06),
            onTap: () {
              unawaited(HapticFeedback.lightImpact());
              ref.read(zeroQuickModeProvider.notifier).state = !quick;
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              child: Text(
                'zero',
                style: TextStyle(
                  color: color.withValues(alpha: quick ? 1 : 0.86),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.6,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A progress label that doubles as a ±5s nudge button.
///
/// The bubble is inline so it never moves the label itself: the left label
/// grows to the right, the right one grows to the left, and the flexible gap
/// between them absorbs the difference.
/// Quick-mode replacement for a time label: plain text naming the page it opens
/// (left → 封面, right → 歌词).
///
/// No capsule, no border, no padding — it is the time label with words instead
/// of digits, so turning quick mode on looks like the same row it was before.
/// It occupies the label's slot, so nothing else in the row moves.
class _QuickEntryPill extends StatelessWidget {
  const _QuickEntryPill({
    required this.text,
    required this.color,
    required this.onTap,
  });

  final String text;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '打开$text页',
      child: GestureDetector(
        key: ValueKey('player-quick-entry-$text'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ProgressLabel extends StatelessWidget {
  const _ProgressLabel({
    required this.text,
    required this.color,
    required this.alignment,
    required this.enabled,
    required this.onTap,
  });

  final String text;
  final Color color;
  final Alignment alignment;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLeft = alignment == Alignment.centerLeft;
    return Semantics(
      button: enabled,
      label: '${isLeft ? '后退' : '前进'} 5 秒',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// The shared hint pill that floats above the progress bar.
///
/// It copies the slider's own value indicator, because a `Slider` only shows
/// that while it is being dragged; the ±5s nudges and the two page entries all
/// report through this one spot so nothing in the row has to move.
class _HintPill extends StatelessWidget {
  const _HintPill({
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A quick-mode entry that replaces one of the two progress labels.
///
/// Height matches the label line so switching modes never shifts the row.
/// Compact action placed on the same row as the elapsed/total labels.
///
/// It keeps the label's 15dp text baseline and uses a 24dp hit box, so the
/// added-to-playlist and remove-from-queue controls do not push the time row.
class _TimeRowAction extends StatelessWidget {
  const _TimeRowAction({
    this.icon,
    this.iconWidget,
    required this.tooltip,
    required this.color,
    required this.onTap,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget Function(Color color)? iconWidget;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glyph = icon;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 24,
          height: 24,
          child: Center(
            child: glyph != null
                ? Icon(glyph, size: 20, color: color)
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: iconWidget!(color),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A quick-mode entry that replaces the playback-mode / queue buttons.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    this.icon,
    this.iconWidget,
    required this.tooltip,
    required this.color,
    required this.onTap,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget Function(Color color)? iconWidget;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glyph = icon;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(fixedSize: const Size.square(48)),
      icon: glyph != null
          ? Icon(glyph, color: color, size: 25)
          : iconWidget!(color),
    );
  }
}

/// Hand-drawn "add to playlist" glyph.
///
/// `Icons.playlist_add_rounded` only fills about half of its box, so it read as
/// a shorter icon next to the download arrow. This draws three lines across the
/// full 25dp box plus the plus sign, so both quick entries have the same
/// optical height.
class _AddToPlaylistIcon extends StatelessWidget {
  const _AddToPlaylistIcon({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 22,
      child: CustomPaint(painter: _AddToPlaylistPainter(color)),
    );
  }
}

class _AddToPlaylistPainter extends CustomPainter {
  _AddToPlaylistPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    // Standard playlist-add geometry on the 25dp box: two long lines on top,
    // a shorter third line that stops before the plus, and the plus centred
    // on the third line's baseline. The whole glyph is shifted up and slightly
    // stretched so its optical bounds (about 3.5dp..19.8dp) line up with the
    // download arrow's bounds, rather than sitting low like the raw 24dp
    // playlist_add path.
    final left = w * 0.14;
    final longRight = w * 0.66;
    final shortRight = w * 0.46;
    final y1 = h * 0.14;
    final y2 = h * 0.40;
    final y3 = h * 0.66;
    canvas.drawLine(Offset(left, y1), Offset(longRight, y1), stroke);
    canvas.drawLine(Offset(left, y2), Offset(longRight, y2), stroke);
    canvas.drawLine(Offset(left, y3), Offset(shortRight, y3), stroke);
    final plusCenter = Offset(w * 0.78, y3);
    final arm = w * 0.13;
    canvas.drawLine(
      Offset(plusCenter.dx - arm, plusCenter.dy),
      Offset(plusCenter.dx + arm, plusCenter.dy),
      stroke,
    );
    canvas.drawLine(
      Offset(plusCenter.dx, plusCenter.dy - arm),
      Offset(plusCenter.dx, plusCenter.dy + arm),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _AddToPlaylistPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _PlaybackModeButton extends StatelessWidget {
  const _PlaybackModeButton({
    required this.color,
    required this.mode,
    required this.enabled,
    required this.onPressed,
  });

  final PlayerPlaybackMode mode;
  final Color color;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final iconColor = enabled ? color : playerMuted(context);
    return IconButton(
      tooltip: mode.label,
      onPressed: enabled ? onPressed : null,
      style: IconButton.styleFrom(fixedSize: const Size.square(48)),
      icon: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.medium,
        switchInCurve: AppMotion.emphasizedDecelerate,
        switchOutCurve: AppMotion.emphasizedAccelerate,
        transitionBuilder: (child, animation) {
          final turns = Tween<double>(begin: -0.08, end: 0).animate(animation);
          return FadeTransition(
            opacity: animation,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.82, end: 1).animate(animation),
              child: RotationTransition(turns: turns, child: child),
            ),
          );
        },
        child: Icon(
          _playbackModeIcon(mode),
          key: ValueKey(mode),
          color: iconColor,
          size: 25,
        ),
      ),
    );
  }
}

IconData _playbackModeIcon(PlayerPlaybackMode mode) {
  return switch (mode) {
    PlayerPlaybackMode.sequence => Icons.format_list_numbered_rounded,
    PlayerPlaybackMode.shuffle => Icons.shuffle_rounded,
    PlayerPlaybackMode.repeatOne => Icons.repeat_one_rounded,
  };
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.color,
    required this.playing,
    required this.showSpinner,
    required this.ended,
    required this.canControl,
    required this.controller,
  });

  final bool playing;
  final Color color;
  final bool showSpinner;
  final bool ended;
  final bool canControl;
  final PlayerController controller;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: canControl
            ? (ended ? controller.replay : controller.toggle)
            : null,
        child: SizedBox(
          width: 72,
          height: 72,
          child: Center(
            child: showSpinner
                ? SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: color,
                    ),
                  )
                : Icon(
                    ended
                        ? Icons.replay_rounded
                        : playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 56,
                    color: canControl ? color : color.withValues(alpha: 0.22),
                  ),
          ),
        ),
      ),
    );
  }
}
