import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../core/models/enums.dart';
import '../../../core/models/music_info.dart';
import '../../../core/ui/app_sheet.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/ui/widgets/app_confirmation_buttons.dart';
import '../../../core/ui/widgets/app_dialog.dart';
import '../../../core/ui/widgets/app_glass_dialog_surface.dart';
import '../../../core/ui/widgets/quality_option_tile.dart';
import '../player_controller.dart';

List<QualityOption> availablePlaybackQualityOptions(PlayerTrack track) {
  final parsedCurrent = Quality.tryFromCode(track.qualityLabel);
  final allOptions = track.availableQualityOptions.isEmpty
      ? [
          for (final quality
              in track.availableQualities.isEmpty
                  ? [?parsedCurrent]
                  : track.availableQualities)
            QualityOption(type: quality),
        ]
      : track.availableQualityOptions;
  // Source-declared qualities remain selectable even when catalogue sizes are
  // absent. Size is optional metadata, not proof of source support.
  return allOptions;
}

String playerQualityLabel(PlayerTrack track) {
  final quality = Quality.tryFromCode(track.qualityLabel);
  if (quality != null && track.sourceLabel == MusicSource.am.label) {
    return qualityName(quality, source: MusicSource.am);
  }
  return switch (quality) {
    Quality.atmosPlus => 'Atmos+',
    Quality.flac24bit => '24-bit FLAC',
    null => track.qualityLabel,
    _ => qualityName(quality),
  };
}

Future<void> showPlaybackQualitySheet(
  BuildContext context,
  WidgetRef ref, {
  required PlayerTrack track,
}) async {
  final options = availablePlaybackQualityOptions(track);
  final current = Quality.tryFromCode(track.qualityLabel);
  if (track.isLocal || options.length < 2) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final controller = ref.read(playerControllerProvider.notifier);
  final selected = await showAppSheet<Quality>(
    context: context,
    detents: prism.snapSheetDetents,
    neutralSurface: true,
    fitsContent: true,
    floating: true,
    builder: (_) => _PlaybackQualitySheet(
      options: options,
      current: current,
      source: track.sourceLabel == MusicSource.am.label ? MusicSource.am : null,
    ),
  );
  if (selected == null || selected == current || !controller.mounted) return;
  if (container.read(playerControllerProvider).track?.id != track.id) {
    if (context.mounted) {
      showAppToast(context, '当前歌曲已变化，请重新选择音质');
    }
    return;
  }
  await controller.switchQuality(selected);
}

class _PlaybackQualitySheet extends StatelessWidget {
  const _PlaybackQualitySheet({
    required this.options,
    required this.current,
    this.source,
  });

  final List<QualityOption> options;
  final Quality? current;
  final MusicSource? source;

  @override
  Widget build(BuildContext context) => AppSheetLayout(
    key: const ValueKey('player-quality-sheet'),
    title: '播放音质',
    centerTitle: true,
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          prism.generateGroup([
            for (final option in options)
              QualityOptionTile(
                key: ValueKey('player-quality-option-${option.type.code}'),
                option: option,
                source: source,
                selected: option.type == current,
                onPressed: () => Navigator.of(context).pop(option.type),
              ),
          ]),
          const prism.ListFooter(text: '切换后保留当前播放进度。'),
        ],
      ),
    ),
  );
}

/// Dialog variant of [showPlaybackQualitySheet], matching the download
/// quality picker's glass dialog: quality chips plus a single confirm action.
///
/// The confirm action switches the current playback quality instead of
/// enqueuing a download.
Future<void> showPlaybackQualityDialog(
  BuildContext context,
  WidgetRef ref, {
  required PlayerTrack track,
}) async {
  final options = availablePlaybackQualityOptions(track);
  final current = Quality.tryFromCode(track.qualityLabel);
  if (track.isLocal || options.length < 2) return;

  final container = ProviderScope.containerOf(context, listen: false);
  final controller = ref.read(playerControllerProvider.notifier);
  final selected = await showAppDialog<Quality>(
    context: context,
    builder: (_) => _PlaybackQualityDialog(
      track: track,
      options: options,
      current: current,
      source: track.sourceLabel == MusicSource.am.label
          ? MusicSource.am
          : null,
    ),
  );
  if (selected == null || selected == current || !controller.mounted) return;
  if (container.read(playerControllerProvider).track?.id != track.id) {
    if (context.mounted) {
      showAppToast(context, '当前歌曲已变化，请重新选择音质');
    }
    return;
  }
  await controller.switchQuality(selected);
}

class _PlaybackQualityDialog extends StatefulWidget {
  const _PlaybackQualityDialog({
    required this.track,
    required this.options,
    required this.current,
    this.source,
  });

  final PlayerTrack track;
  final List<QualityOption> options;
  final Quality? current;
  final MusicSource? source;

  @override
  State<_PlaybackQualityDialog> createState() => _PlaybackQualityDialogState();
}

class _PlaybackQualityDialogState extends State<_PlaybackQualityDialog> {
  late Quality _selected = widget.current ?? widget.options.first.type;

  String _optionLabel(QualityOption option) {
    final size = option.size?.trim();
    final label = widget.source == MusicSource.am
        ? qualityName(option.type, source: MusicSource.am)
        : option.type.code;
    return (size == null || size.isEmpty) ? label : '$label · $size';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Keep the selection valid if the current quality is not in the list.
    if (!widget.options.any((option) => option.type == _selected)) {
      _selected = widget.options.first.type;
    }
    final artist = widget.track.artist.trim();
    final album = widget.track.album.trim();
    return AppGlassDialogSurface(
      maxWidth: 420,
      inset: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.secondaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.graphic_eq_rounded,
                      color: scheme.onSecondaryContainer,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '选择播放音质',
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.track.title,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                [
                  artist.isEmpty ? '未知歌手' : artist,
                  if (album.isNotEmpty) album,
                ].join(' · '),
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in widget.options)
                    prism.Chip(
                      label: _optionLabel(option),
                      selected: _selected == option.type,
                      onPressed: () =>
                          setState(() => _selected = option.type),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              AppConfirmationButtons(
                onCancel: () => Navigator.of(context).maybePop(),
                onConfirm: () => Navigator.of(context).pop(_selected),
                confirmChild: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_rounded,
                      size: 22,
                      color: scheme.onPrimary,
                    ),
                    const SizedBox(width: 8),
                    const Text('确认切换'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
