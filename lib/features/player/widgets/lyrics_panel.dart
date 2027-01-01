import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/settings_store.dart';
import '../../../theme/app_motion.dart';
import '../player_controller.dart';
import '../zero_quick_mode.dart';
import 'karaoke_lyrics_view.dart';
import 'player_corner_action.dart';
import 'player_layout.dart';
import 'player_palette.dart';
import 'player_slider_thumb_shape.dart';
import 'track_change_switcher.dart';

class LyricsPanel extends ConsumerStatefulWidget {
  const LyricsPanel({
    super.key,
    this.edgeFadeEnabled = true,
    this.horizontalPadding = playerContentInset,
    this.documentLive = true,
  });

  final bool edgeFadeEnabled;
  final double horizontalPadding;

  /// False while the pager is moving. Freezes lyric auto-scroll, timers and
  /// per-line animation work even though PageView keeps adjacent pages mounted.
  final bool documentLive;

  @override
  ConsumerState<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends ConsumerState<LyricsPanel> {
  bool _showTranslation = true;

  @override
  Widget build(BuildContext context) {
    // Everything here changes only on track switch / lyric load; the
    // per-tick `position` is consumed inside KaraokeLyricsView.
    final vm = ref.watch(
      playerControllerProvider.select(
        (s) => (
          lyricLoading: s.lyricLoading,
          lyrics: s.lyrics,
          localWithoutLyrics: s.track?.isLocal ?? false,
        ),
      ),
    );
    final localWithoutLyrics = vm.localWithoutLyrics;
    final hasTranslation = vm.lyrics.lines.any((line) {
      final translation = line.translation?.trim();
      return translation != null && translation.isNotEmpty;
    });
    final hasRoman = vm.lyrics.lines.any((line) {
      final roman = line.roman?.trim();
      return roman != null && roman.isNotEmpty;
    });
    final hasExtraLyrics = hasTranslation || hasRoman;
    final quickMode = ref.watch(zeroQuickModeProvider);
    final Widget child;
    final String transitionKey;
    if (vm.lyricLoading) {
      transitionKey = 'lyric-loading';
      child = const _LyricStatus(
        icon: Icons.graphic_eq_rounded,
        title: '歌词加载中',
      );
    } else if (vm.lyrics.isEmpty) {
      transitionKey = 'lyric-empty';
      child = _LyricStatus(
        icon: localWithoutLyrics
            ? Icons.library_music_rounded
            : Icons.lyrics_outlined,
        title: localWithoutLyrics ? '本地播放' : '暂无歌词',
        subtitle: localWithoutLyrics ? '未找到歌词' : null,
      );
    } else {
      final lyricsKey = identityHashCode(vm.lyrics).toString();
      transitionKey = lyricsKey;
      child = Column(
        children: [
          Expanded(
            child: KaraokeLyricsView(
              key: ValueKey('lyrics-view-$lyricsKey'),
              lyrics: vm.lyrics,
              showTranslation: hasExtraLyrics && _showTranslation,
              edgeFadeEnabled: widget.edgeFadeEnabled,
              horizontalPadding: widget.horizontalPadding,
            ),
          ),
          // Quick mode lifts the translation toggle up and turns this row into
          // a small tuning panel: translation switch on top, lyric weight and
          // size sliders below it.
          if (quickMode)
            _ZeroLyricTuning(
              horizontalPadding: widget.horizontalPadding,
              hasExtraLyrics: hasExtraLyrics,
              showTranslation: _showTranslation,
              hasTranslation: hasTranslation,
              hasRoman: hasRoman,
              onToggleTranslation: () {
                setState(() => _showTranslation = !_showTranslation);
              },
            )
          else if (hasExtraLyrics)
            _LyricsTranslationToggle(
              horizontalPadding: widget.horizontalPadding,
              showTranslation: _showTranslation,
              hasTranslation: hasTranslation,
              hasRoman: hasRoman,
              onTap: () {
                setState(() => _showTranslation = !_showTranslation);
              },
            ),
        ],
      );
    }
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final contentKey = ValueKey(transitionKey);
    // A document change only fades. Moving/scaling the whole masked viewport
    // made the outgoing and incoming blurred lyric lists expensive to draw.
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 500),
        reverseDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        switchInCurve: const Cubic(0.4, 0, 0.2, 1),
        switchOutCurve: const Cubic(0.4, 0, 0.2, 1),
        layoutBuilder: (currentChild, previousChildren) => TrackChangeLayout(
          expand: true,
          currentChild: currentChild,
          previousChildren: previousChildren,
        ),
        transitionBuilder: (transitionChild, animation) {
          final incoming = transitionChild.key == contentKey;
          return FadeTransition(
            opacity: animation,
            child: LyricDocumentScope(
              live: incoming && widget.documentLive,
              child: RepaintBoundary(child: transitionChild),
            ),
          );
        },
        child: KeyedSubtree(key: contentKey, child: child),
      ),
    );
  }
}

class _LyricsTranslationToggle extends StatelessWidget {
  const _LyricsTranslationToggle({
    required this.horizontalPadding,
    required this.showTranslation,
    required this.hasTranslation,
    required this.hasRoman,
    required this.onTap,
  });

  final bool showTranslation;
  final double horizontalPadding;
  final bool hasTranslation;
  final bool hasRoman;
  final VoidCallback onTap;

  String get _buttonText {
    if (!hasTranslation && hasRoman) {
      return showTranslation ? '隐藏罗马音' : '显示罗马音';
    }
    return showTranslation ? '隐藏翻译' : '显示翻译';
  }

  String get _tooltipMessage {
    if (!hasTranslation && hasRoman) {
      return showTranslation ? '隐藏罗马音歌词' : '显示罗马音歌词';
    }
    if (hasTranslation && hasRoman) {
      return showTranslation ? '隐藏歌词翻译及罗马音' : '显示歌词翻译及罗马音';
    }
    return showTranslation ? '隐藏歌词翻译' : '显示歌词翻译';
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.medium;
    final buttonText = _buttonText;
    final tooltipMessage = _tooltipMessage;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 4, horizontalPadding, 10),
      child: Align(
        alignment: Alignment.centerRight,
        child: Tooltip(
          message: tooltipMessage,
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.emphasized,
            decoration: BoxDecoration(
              color: playerInk(
                context,
              ).withValues(alpha: showTranslation ? 0.11 : 0.06),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedRotation(
                        turns: showTranslation ? 0 : -0.08,
                        duration: duration,
                        curve: AppMotion.emphasized,
                        child: Icon(
                          Icons.translate_rounded,
                          color: playerInk(context).withValues(alpha: 0.76),
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedSize(
                        duration: duration,
                        curve: AppMotion.emphasized,
                        child: AnimatedSwitcher(
                          duration: duration,
                          switchInCurve: AppMotion.emphasizedDecelerate,
                          switchOutCurve: AppMotion.emphasizedAccelerate,
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.18),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            );
                          },
                          child: Text(
                            buttonText,
                            key: ValueKey(buttonText),
                            style: TextStyle(
                              color: playerInk(context).withValues(alpha: 0.78),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricStatus extends StatelessWidget {
  const _LyricStatus({required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: playerMuted(context)),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: playerInk(context),
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: playerMuted(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Quick-mode tuning panel under the lyrics: the translation switch moves up
/// to the top row (with a one-tap reset pill when the typography was changed),
/// and two sliders take the rows below it.
///
/// Both sliders copy the progress bar's look — same track height, colours and
/// thumb — because that is the slider language this app already uses. Values
/// stay local while dragging and are persisted once on release, so dragging
/// never rewrites preferences frame by frame.
class _ZeroLyricTuning extends ConsumerStatefulWidget {
  const _ZeroLyricTuning({
    required this.horizontalPadding,
    required this.hasExtraLyrics,
    required this.showTranslation,
    required this.hasTranslation,
    required this.hasRoman,
    required this.onToggleTranslation,
  });

  final double horizontalPadding;
  final bool hasExtraLyrics;
  final bool showTranslation;
  final bool hasTranslation;
  final bool hasRoman;
  final VoidCallback onToggleTranslation;

  @override
  ConsumerState<_ZeroLyricTuning> createState() => _ZeroLyricTuningState();
}

class _ZeroLyricTuningState extends ConsumerState<_ZeroLyricTuning> {
  double? _weightDraft;
  double? _sizeDraft;

  /// Mirrors the dragged values onto the lyrics while the finger is down, so
  /// the change is visible in the lyric area instead of only on the thumb.
  void _preview({required double weight, required double size}) {
    ref.read(lyricFontPreviewProvider.notifier).state = (
      weight: weight,
      size: size,
    );
  }

  void _clearPreview() {
    ref.read(lyricFontPreviewProvider.notifier).state = null;
  }

  void _commit({double? weight, double? size}) {
    final notifier = ref.read(settingsProvider.notifier);
    notifier.setLyricFontStyle(
      weight: weight ?? ref.read(settingsProvider).lyricFontWeight,
      size: size ?? ref.read(settingsProvider).lyricFontSize,
    );
    _clearPreview();
    setState(() {
      _weightDraft = null;
      _sizeDraft = null;
    });
  }

  @override
  void dispose() {
    // Leaving quick mode mid-drag must not strand a preview value.
    _clearPreview();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the panel in sync when the value changes elsewhere (reset, settings
    // page) without fighting an in-progress drag.
    final settings = ref.watch(
      settingsProvider.select(
        (s) => (weight: s.lyricFontWeight, size: s.lyricFontSize),
      ),
    );
    final weight = _weightDraft ?? settings.weight;
    final size = _sizeDraft ?? settings.size;
    final isDefault =
        weight == kLyricFontWeightDefault && size == kLyricFontSizeDefault;
    final translationLabel = widget.hasTranslation || !widget.hasRoman
        ? (widget.showTranslation ? '隐藏翻译' : '显示翻译')
        : (widget.showTranslation ? '隐藏罗马音' : '显示罗马音');
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.horizontalPadding,
        4,
        widget.horizontalPadding,
        10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const ValueKey('player-lyric-tuning-header'),
            children: [
              if (!isDefault)
                PlayerCornerAction(
                  key: const ValueKey('player-lyric-tuning-reset'),
                  icon: Icons.settings_backup_restore_rounded,
                  label: '恢复默认',
                  tooltip: '恢复默认歌词字体粗细与大小',
                  onTap: () => _commit(
                    weight: kLyricFontWeightDefault,
                    size: kLyricFontSizeDefault,
                  ),
                ),
              const Spacer(),
              if (widget.hasExtraLyrics)
                PlayerCornerAction(
                  key: const ValueKey('player-lyric-tuning-translation'),
                  icon: Icons.translate_rounded,
                  label: translationLabel,
                  active: widget.showTranslation,
                  tooltip: widget.showTranslation ? '隐藏歌词翻译及罗马音' : '显示歌词翻译及罗马音',
                  onTap: widget.onToggleTranslation,
                ),
            ],
          ),
          const SizedBox(height: 6),
          _LyricTuningSlider(
            key: const ValueKey('player-lyric-weight-slider'),
            label: '字体粗细',
            value: weight,
            min: kLyricFontWeightMin,
            max: kLyricFontWeightMax,
            step: 100,
            onChanged: (value) {
              setState(() => _weightDraft = value);
              // Preview on the lyrics themselves while the finger is down.
              _preview(weight: value, size: size);
            },
            onChangeEnd: (value) {
              setState(() => _weightDraft = value);
              _commit(weight: value, size: size);
            },
          ),
          _LyricTuningSlider(
            key: const ValueKey('player-lyric-size-slider'),
            label: '字体大小',
            value: size,
            min: kLyricFontSizeMin,
            max: kLyricFontSizeMax,
            step: 1,
            onChanged: (value) {
              setState(() => _sizeDraft = value);
              _preview(weight: weight, size: value);
            },
            onChangeEnd: (value) {
              setState(() => _sizeDraft = value);
              _commit(weight: weight, size: value);
            },
          ),
        ],
      ),
    );
  }
}

/// One labelled slider row: name on the left, progress-bar-styled slider in
/// the middle, current value on the right in tabular figures so the slider
/// never shifts when the number gains a digit.
class _LyricTuningSlider extends StatelessWidget {
  const _LyricTuningSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  double _snap(double raw) =>
      ((raw / step).round() * step).clamp(min, max).toDouble();

  @override
  Widget build(BuildContext context) {
    final ink = playerInk(context);
    final divisions = ((max - min) / step).round();
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: playerMuted(context),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              trackShape: const RoundedRectSliderTrackShape(),
              activeTrackColor: ink,
              inactiveTrackColor: ink.withValues(alpha: 0.22),
              thumbColor: ink,
              overlayColor: ink.withValues(alpha: 0.10),
              thumbShape: PlayerSliderThumbShape(
                disableAnimations: MediaQuery.disableAnimationsOf(context),
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              showValueIndicator: ShowValueIndicator.never,
            ),
            child: SizedBox(
              height: 26,
              child: Slider(
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                divisions: divisions > 0 ? divisions : null,
                onChanged: (next) => onChanged(_snap(next)),
                onChangeEnd: (next) => onChangeEnd(_snap(next)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 34,
          child: Text(
            '${value.round()}',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: playerMuted(context),
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
