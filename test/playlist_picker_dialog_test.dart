import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/models/music_info.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';
import 'package:cy_shine_music/features/playlists/playlist_store.dart';
import 'package:cy_shine_music/features/playlists/widgets/playlist_picker_dialog.dart';

import 'helpers/prism_test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('picker copy follows the action it belongs to', (tester) async {
    final container = await _pumpPicker(tester);

    await _openPicker(tester, container, title: '选择播放歌单', confirm: '开始播放');
    expect(find.text('选择播放歌单'), findsOneWidget);
    expect(find.text('开始播放'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    await _openPicker(tester, container, title: '选择添加歌单', confirm: '确定添加');
    expect(find.text('选择添加歌单'), findsOneWidget);
    expect(find.text('确定添加'), findsOneWidget);
  });

  testWidgets('editing renames inline and creates the extra blank row', (
    tester,
  ) async {
    final container = await _pumpPicker(tester);
    final id = container.read(localPlaylistsProvider).first.id;
    await _openPicker(tester, container, title: '选择播放歌单', confirm: '开始播放');

    await tester.tap(find.byKey(const ValueKey('playlist-picker-edit')));
    await tester.pumpAndSettle();

    final rename = find.byKey(ValueKey('playlist-rename-$id'));
    expect(rename, findsOneWidget);
    expect(find.byKey(const ValueKey('playlist-create')), findsOneWidget);

    await tester.enterText(rename, '通勤歌单');
    await tester.enterText(
      find.byKey(const ValueKey('playlist-create')),
      '夜晚',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-picker-editing-done')));
    await tester.pumpAndSettle();

    final playlists = container.read(localPlaylistsProvider);
    expect(playlists.length, 2);
    expect(playlists.map((list) => list.name), containsAll(['通勤歌单', '夜晚']));
    expect(find.byKey(ValueKey('playlist-rename-$id')), findsNothing);
  });

  testWidgets('clearing a playlist name deletes it', (tester) async {
    final container = await _pumpPicker(tester);
    await container.read(localPlaylistsProvider.notifier).create('待删除');
    final target = container
        .read(localPlaylistsProvider)
        .firstWhere((list) => list.name == '待删除');
    await _openPicker(tester, container, title: '选择播放歌单', confirm: '开始播放');

    await tester.tap(find.byKey(const ValueKey('playlist-picker-edit')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(ValueKey('playlist-rename-${target.id}')),
      '',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-picker-editing-done')));
    await tester.pumpAndSettle();

    final playlists = container.read(localPlaylistsProvider);
    expect(playlists.map((list) => list.name), isNot(contains('待删除')));
    expect(playlists.length, 1);

    // Let the "已删除歌单" toast timer expire so no pending timer is left.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('the picker preselects the playlist given as its default', (
    tester,
  ) async {
    final container = await _pumpPicker(tester);
    final second = await container
        .read(localPlaylistsProvider.notifier)
        .create('第二');
    await _openPicker(
      tester,
      container,
      title: '选择播放歌单',
      confirm: '开始播放',
      initialSelectionId: second.id,
    );

    expect(
      find.descendant(
        of: find.byKey(ValueKey('playlist-picker-${second.id}')),
        matching: find.byIcon(Icons.check_circle_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the add dialog reopens on the playlist used last time', (
    tester,
  ) async {
    final container = await _pumpPicker(tester);
    final second = await container
        .read(localPlaylistsProvider.notifier)
        .create('第二');
    final prefs = container.read(sharedPreferencesProvider);
    await prefs.setString(playlistPickerLastAddKey, second.id);

    await tester.tap(find.text('openAdd'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(ValueKey('playlist-picker-${second.id}')),
        matching: find.byIcon(Icons.check_circle_rounded),
      ),
      findsOneWidget,
    );

    // One tap on 确定添加 is enough: the target was already chosen.
    await tester.tap(find.text('确定添加'));
    await tester.pumpAndSettle();
    expect(prefs.getString(playlistPickerLastAddKey), second.id);
    expect(
      container
          .read(localPlaylistsProvider)
          .firstWhere((list) => list.id == second.id)
          .tracks,
      isNotEmpty,
    );

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('an empty extra row creates nothing', (tester) async {
    final container = await _pumpPicker(tester);
    await _openPicker(tester, container, title: '选择播放歌单', confirm: '开始播放');

    await tester.tap(find.byKey(const ValueKey('playlist-picker-edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('playlist-picker-editing-done')));
    await tester.pumpAndSettle();

    expect(container.read(localPlaylistsProvider).length, 1);
  });
}

Future<ProviderContainer> _pumpPicker(WidgetTester tester) async {
  final preferences = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
  );
  addTearDown(container.dispose);
  await container.read(localPlaylistsProvider.notifier).create('默认歌单');

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: buildPrismTestEnvironment,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: TextButton(
                onPressed: () => unawaited(
                  showAddMusicToPlaylistDialog(
                    context,
                    ref,
                    MusicInfo.fromJson(const {
                      'id': 'm-1',
                      'name': '测试歌曲',
                      'singer': '测试歌手',
                      'source': 'wy',
                      'interval': '03:00',
                      'meta': {'songId': 'm-1', 'albumName': '测试专辑'},
                    }),
                  ),
                ),
                child: const Text('openAdd'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _openPicker(
  WidgetTester tester,
  ProviderContainer container, {
  required String title,
  required String confirm,
  String? initialSelectionId,
}) async {
  final playlists = container.read(localPlaylistsProvider);
  expect(playlists, isNotEmpty);
  final context = tester.element(find.byType(Scaffold));
  unawaited(
    showPlaylistPickerDialog(
      context,
      title: title,
      subtitle: '共 ${playlists.length} 个歌单',
      icon: Icons.queue_music_rounded,
      confirmLabel: confirm,
      initialSelectionId: initialSelectionId,
    ),
  );
  await tester.pumpAndSettle();
}
