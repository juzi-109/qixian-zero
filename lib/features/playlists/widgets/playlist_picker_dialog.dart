import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/music_info.dart';
import '../../../core/storage/settings_store.dart';
import '../../../core/ui/app_toast.dart';
import '../../../core/ui/widgets/app_confirmation_buttons.dart';
import '../../../core/ui/widgets/app_dialog.dart';
import '../../../core/ui/widgets/app_glass_dialog_surface.dart';
import '../../downloads/download_history_store.dart';
import '../../player/player_controller.dart';
import '../playlist_models.dart';
import '../playlist_store.dart';
import '../resolved_playlist_track.dart';
import 'playlist_artwork.dart';

/// Remembers the playlist picked last, so the next open is one tap shorter.
///
/// 切换歌单 and 添加到歌单 remember their own target: switching a queue and
/// filing a song are different habits, and one should not steer the other.
const String playlistPickerLastSwitchKey = 'playlist_picker_last_switch_id';
const String playlistPickerLastAddKey = 'playlist_picker_last_add_id';

String? _rememberedPlaylistId(
  WidgetRef ref,
  String key,
  List<LocalPlaylist> playlists,
) {
  final id = ref.read(sharedPreferencesProvider).getString(key);
  if (id == null) return null;
  // A deleted playlist must not linger as a default selection.
  return playlists.any((list) => list.id == id) ? id : null;
}

void _rememberPlaylistId(WidgetRef ref, String key, String id) {
  unawaited(ref.read(sharedPreferencesProvider).setString(key, id));
}

/// The playlist picker used by the player's quick actions.
///
/// It is the download/quality dialog's twin — same 420 glass surface, same
/// 42 avatar, same chip row height and the same confirm/cancel pair — so the
/// three quick actions (下载 / 切换歌单 / 添加到歌单) read as one control.
Future<LocalPlaylist?> showPlaylistPickerDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required String confirmLabel,
  String? initialSelectionId,
}) {
  return showAppDialog<LocalPlaylist>(
    context: context,
    builder: (_) => _PlaylistPickerDialog(
      title: title,
      subtitle: subtitle,
      icon: icon,
      confirmLabel: confirmLabel,
      initialSelectionId: initialSelectionId,
    ),
  );
}

/// Switches the playback queue to another local playlist and starts playing.
///
/// The starting track follows the current playback mode: shuffle picks a random
/// entry, every other mode starts from the first track, so "切换歌单" behaves
/// like pressing play-all on that playlist.
Future<void> showSwitchPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final playlists = ref.read(localPlaylistsProvider);
  final picked = await showPlaylistPickerDialog(
    context,
    title: '选择播放歌单',
    subtitle: playlists.isEmpty ? '还没有歌单' : '共 ${playlists.length} 个歌单',
    icon: Icons.queue_music_rounded,
    confirmLabel: '开始播放',
    initialSelectionId: _rememberedPlaylistId(
      ref,
      playlistPickerLastSwitchKey,
      playlists,
    ),
  );
  if (picked == null || !context.mounted) return;

  final queue = _queueForPlaylist(ref, picked);
  if (queue.isEmpty) {
    showAppToast(
      context,
      '「${picked.name}」还没有可播放的歌曲',
      type: AppToastType.warning,
    );
    return;
  }
  final controller = ref.read(playerControllerProvider.notifier);
  final shuffle =
      ref.read(playerControllerProvider).playbackMode ==
      PlayerPlaybackMode.shuffle;
  final start = shuffle
      ? queue[math.Random().nextInt(queue.length)]
      : queue.first;
  await controller.playFromPlaylistQueue(start, queue, playlistId: picked.id);
  _rememberPlaylistId(ref, playlistPickerLastSwitchKey, picked.id);
}

/// Adds [music] to a local playlist through the same glass dialog.
Future<void> showAddMusicToPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  MusicInfo music,
) async {
  final picked = await showPlaylistPickerDialog(
    context,
    title: '选择添加歌单',
    subtitle: music.name,
    icon: Icons.playlist_add_rounded,
    confirmLabel: '确定添加',
    initialSelectionId: _rememberedPlaylistId(
      ref,
      playlistPickerLastAddKey,
      ref.read(localPlaylistsProvider),
    ),
  );
  if (picked == null || !context.mounted) return;

  final store = ref.read(localPlaylistsProvider.notifier);
  final playlist = store.byId(picked.id);
  if (playlist == null) {
    showAppToast(context, '歌单不存在或已被删除', type: AppToastType.warning);
    return;
  }
  try {
    final added = await store.addMusic(picked.id, music);
    _rememberPlaylistId(ref, playlistPickerLastAddKey, picked.id);
    if (!context.mounted) return;
    showAppToast(
      context,
      added == 0 ? '歌曲已在「${playlist.name}」中' : '已添加到「${playlist.name}」',
      type: added == 0 ? AppToastType.info : AppToastType.success,
    );
  } catch (error) {
    if (!context.mounted) return;
    showAppToast(context, '添加到歌单失败：$error', type: AppToastType.error);
  }
}

/// Builds the playable queue for a playlist, preferring downloaded files and
/// falling back to the online entry exactly like the playlist detail page.
List<DownloadHistoryEntry> _queueForPlaylist(
  WidgetRef ref,
  LocalPlaylist list,
) {
  final history = ref.read(downloadHistoryProvider);
  final index = LocalHistoryIndex(history);
  return [
    for (final track in list.tracks)
      if (index.resolve(track, list.id) ??
              track.toQueueEntry(playlistId: list.id)
          case final entry?)
        entry,
  ];
}

class _PlaylistPickerDialog extends ConsumerStatefulWidget {
  const _PlaylistPickerDialog({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.confirmLabel,
    this.initialSelectionId,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final String confirmLabel;

  /// Playlist restored from the previous visit, if it still exists.
  final String? initialSelectionId;

  @override
  ConsumerState<_PlaylistPickerDialog> createState() =>
      _PlaylistPickerDialogState();
}

class _PlaylistPickerDialogState extends ConsumerState<_PlaylistPickerDialog> {
  String? _selectedId;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialSelectionId;
  }

  final Map<String, TextEditingController> _nameControllers = {};
  final TextEditingController _newController = TextEditingController();

  @override
  void dispose() {
    for (final controller in _nameControllers.values) {
      controller.dispose();
    }
    _newController.dispose();
    super.dispose();
  }

  TextEditingController _controllerFor(LocalPlaylist playlist) =>
      _nameControllers.putIfAbsent(
        playlist.id,
        () => TextEditingController(text: playlist.name),
      );

  void _toggleEditing() {
    if (_editing) {
      unawaited(_finishEditing());
      return;
    }
    setState(() {
      _editing = true;
      _selectedId = null;
    });
  }

  /// Applies inline renames, deletes the playlists whose name was cleared, and
  /// creates the extra row's playlist when it holds text; an empty extra row is
  /// simply dropped.
  Future<void> _finishEditing() async {
    final store = ref.read(localPlaylistsProvider.notifier);
    final playlists = ref.read(localPlaylistsProvider);
    String? failure;
    final deleted = <String>[];
    for (final playlist in playlists) {
      final name = _nameControllers[playlist.id]?.text.trim() ?? '';
      if (name == playlist.name) continue;
      if (name.isEmpty) {
        // Clearing the name is the delete gesture for that row.
        try {
          if (await store.delete(playlist.id)) deleted.add(playlist.name);
        } catch (error) {
          failure ??= '删除「${playlist.name}」失败：$error';
        }
        continue;
      }
      try {
        await store.rename(playlist.id, name);
      } catch (error) {
        failure ??= '重命名失败：$error';
      }
    }
    final created = _newController.text.trim();
    if (created.isNotEmpty) {
      try {
        await store.create(created);
      } catch (error) {
        failure ??= '新建歌单失败：$error';
      }
    }
    if (!mounted) return;
    setState(() {
      _editing = false;
      for (final controller in _nameControllers.values) {
        controller.dispose();
      }
      _nameControllers.clear();
      _newController.clear();
    });
    if (failure != null) {
      showAppToast(context, failure, type: AppToastType.warning);
    } else if (deleted.isNotEmpty) {
      showAppToast(
        context,
        '已删除歌单「${deleted.join('」「')}」',
        type: AppToastType.info,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playlists = ref.watch(localPlaylistsProvider);
    final selected = playlists
        .where((list) => list.id == _selectedId)
        .firstOrNull;
    // Keep the selection valid when a playlist disappears while open.
    if (_selectedId != null && selected == null) {
      _selectedId = null;
    }
    // Never grow past the free space between the top and bottom bars.
    final media = MediaQuery.of(context);
    final listMaxHeight = math.min(
      320.0,
      math.max(
        120.0,
        media.size.height - media.padding.top - media.padding.bottom - 300,
      ),
    );
    return AppGlassDialogSurface(
      maxWidth: 420,
      inset: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
                    widget.icon,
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
                        widget.title,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.subtitle,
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
                // Inline editor: rename every existing playlist and create one
                // extra one from the blank row at the end of the list.
                if (_editing)
                  TextButton(
                    key: const ValueKey('playlist-picker-editing-done'),
                    onPressed: _toggleEditing,
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.onSurface,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      '完成',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                else
                  IconButton(
                    key: const ValueKey('playlist-picker-edit'),
                    tooltip: '编辑歌单',
                    onPressed: _toggleEditing,
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    color: scheme.onSurfaceVariant,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (playlists.isEmpty && !_editing)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 26),
                child: Text(
                  '还没有歌单，先在「我的歌单」里建一个吧',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: listMaxHeight),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final playlist in playlists)
                        if (_editing)
                          _PlaylistEditRow(
                            playlist: playlist,
                            controller: _controllerFor(playlist),
                          )
                        else
                          _PlaylistRow(
                            playlist: playlist,
                            selected: playlist.id == _selectedId,
                            onTap: () =>
                                setState(() => _selectedId = playlist.id),
                          ),
                      if (_editing) _NewPlaylistRow(controller: _newController),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 18),
            AppConfirmationButtons(
              onCancel: () => Navigator.of(context).maybePop(),
              onConfirm: selected == null
                  ? null
                  : () => Navigator.of(context).pop(selected),
              confirmChild: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.check_rounded, size: 22, color: scheme.onPrimary),
                  const SizedBox(width: 8),
                  Text(widget.confirmLabel),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.selected,
    required this.onTap,
  });

  final LocalPlaylist playlist;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('playlist-picker-${playlist.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                _PlaylistCoverThumb(playlist: playlist, size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected
                              ? scheme.onSecondaryContainer
                              : scheme.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${playlist.tracks.length} 首',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 20,
                    color: scheme.onSecondaryContainer,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Editable row: the name becomes an inline field, committed when "完成" is
/// pressed so a half-typed name never becomes a rename.
class _PlaylistEditRow extends StatelessWidget {
  const _PlaylistEditRow({required this.playlist, required this.controller});

  final LocalPlaylist playlist;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.32),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              _PlaylistCoverThumb(playlist: playlist, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: ValueKey('playlist-rename-${playlist.id}'),
                  controller: controller,
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: '歌单名称（留空则删除）',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${playlist.tracks.length} 首',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Blank row under the list: typing a name creates a playlist, leaving it
/// empty creates nothing.
class _NewPlaylistRow extends StatelessWidget {
  const _NewPlaylistRow({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.add_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('playlist-create'),
                  controller: controller,
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText: '新建歌单（留空则忽略）',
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

class _PlaylistCoverThumb extends StatelessWidget {
  const _PlaylistCoverThumb({required this.playlist, required this.size});

  final LocalPlaylist playlist;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.queue_music_rounded,
        size: 20,
        color: scheme.onSurfaceVariant,
      ),
    );
    final cover = playlist.coverUrl?.trim();
    if (cover != null && cover.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: size,
          height: size,
          child: Image.network(
            cover,
            fit: BoxFit.cover,
            errorBuilder: (_, e, s) => placeholder,
          ),
        ),
      );
    }
    // Same fallback as the playlist list: the artwork of the track added last,
    // including embedded artwork of downloaded files.
    final fallback = playlistCoverFallbackTrack(playlist);
    if (fallback == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(width: size, height: size, child: placeholder),
      );
    }
    return PlaylistTrackArtwork(
      localPath: fallback.localPath,
      picUrl: fallback.picUrl,
      size: size,
      radius: 10,
      placeholder: placeholder,
    );
  }
}
