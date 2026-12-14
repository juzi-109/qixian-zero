import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/core/storage/settings_store.dart';
import 'package:cy_shine_music/core/ui/app_scrollbar.dart';
import 'package:cy_shine_music/features/downloads/download_history_entry.dart';
import 'package:cy_shine_music/features/player/player_audio_handler.dart';
import 'package:cy_shine_music/features/player/player_controller.dart';
import 'package:cy_shine_music/features/player/recent_playlist_store.dart';
import 'package:cy_shine_music/features/player/recent_play_store.dart';
import 'package:cy_shine_music/features/playlists/playlist_models.dart';
import 'package:cy_shine_music/features/playlists/playlist_store.dart';
import 'package:cy_shine_music/features/shell/gesture_launcher_scope.dart';
import 'package:cy_shine_music/features/shell/recent_index_scope.dart';

DownloadHistoryEntry _song(String id, String name) {
  return DownloadHistoryEntry(
    id: 'entry-$id',
    musicId: id,
    name: name,
    singer: '歌手$id',
    albumName: '专辑',
    sourceCode: MusicSource.tx.code,
    qualityCode: Quality.k320.code,
    status: DownloadHistoryStatus.completed,
    createdAt: DateTime(2026, 12, 15),
    picUrl: 'https://example.com/$id.jpg',
    musicJson: {
      'id': id,
      'name': name,
      'singer': '歌手$id',
      'source': MusicSource.tx.code,
      'meta': {
        'songId': id,
        'albumName': '专辑',
        'picUrl': 'https://example.com/$id.jpg',
        'qualitys': [],
      },
    },
  );
}

Future<SharedPreferences> _prefsWith({
  List<LocalPlaylist> playlists = const [],
  List<DownloadHistoryEntry> songs = const [],
  List<String> playedPlaylists = const [],
  List<RecentPlayedPlaylist> playedPlaylistSnapshots = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    localPlaylistsStorageKey: [
      for (final playlist in playlists) jsonEncode(playlist.toJson()),
    ],
    if (songs.isNotEmpty)
      recentPlaysStorageKey: jsonEncode([
        for (final song in songs) song.toJson(),
      ]),
    if (playedPlaylists.isNotEmpty)
      recentPlayedPlaylistsStorageKey: jsonEncode(playedPlaylists),
    if (playedPlaylistSnapshots.isNotEmpty)
      recentPlayedPlaylistsStorageKey: jsonEncode([
        for (final playlist in playedPlaylistSnapshots) playlist.toJson(),
      ]),
  });
  return SharedPreferences.getInstance();
}

Widget _app(
  SharedPreferences prefs,
  Widget child, {
  ValueChanged<LocalPlaylist>? onPlaylist,
  ValueChanged<DownloadHistoryEntry>? onSong,
  ValueChanged<RecentPlayedPlaylist>? onOnlinePlaylist,
  ValueChanged<DownloadHistoryEntry>? onDownload,
  bool Function(ScrollNotification)? onScroll,
}) {
  return ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: RecentIndexScope(
          onPlaylistSelected: onPlaylist,
          onSongSelected: onSong,
          onOnlinePlaylistSelected: onOnlinePlaylist,
          onSongDownload: onDownload,
          onScrollNotification: onScroll,
          child: child,
        ),
      ),
    ),
  );
}

Future<void> _edgeDrag(WidgetTester tester, Offset start, double dy) async {
  final gesture = await tester.startGesture(start, pointer: 71);
  var moved = 0.0;
  final step = dy.isNegative ? -4.0 : 4.0;
  while (moved.abs() < dy.abs()) {
    await gesture.moveBy(Offset(0, step));
    moved += step;
    await tester.pump(const Duration(milliseconds: 8));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('edge swipe opens the recent index from either side', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime(2026, 12, 15, 12);
    final playlists = [
      for (var index = 1; index <= 6; index++)
        LocalPlaylist(
          id: 'p$index',
          name: '歌单 $index',
          tracks: const [],
          createdAt: now.add(Duration(minutes: index)),
          updatedAt: now.add(Duration(minutes: index)),
        ),
    ];
    final songs = [_song('a', '歌曲 A'), _song('b', '歌曲 B')];
    final prefs = await _prefsWith(
      playlists: playlists,
      songs: songs,
      playedPlaylists: const ['p2', 'p5'],
    );
    final openedPlaylists = <String>[];
    final openedSongs = <String>[];

    await tester.pumpWidget(
      _app(
        prefs,
        const SizedBox.expand(),
        onPlaylist: (p) => openedPlaylists.add(p.id),
        onSong: (s) => openedSongs.add(s.id),
      ),
    );

    await _edgeDrag(tester, const Offset(6, 420), -80);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('recent-index-panel'))),
      const Size(500, 1200),
    );
    expect(find.text('最近索引'), findsOneWidget);
    expect(find.text('最近播放歌曲'), findsOneWidget);
    expect(find.text('最近播放歌单'), findsOneWidget);
    expect(find.text('最近创建歌单'), findsOneWidget);
    // All created playlists are indexed, newest first.
    expect(
      find.byKey(const ValueKey('recent-index-playlist-p6')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('recent-index-playlist-p1')),
      findsOneWidget,
    );
    // Played playlists keep their recent-play order.
    expect(
      find.byKey(const ValueKey('recent-index-played-playlist-p2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('recent-index-played-playlist-p5')),
      findsOneWidget,
    );
    expect(find.text('歌曲 A'), findsOneWidget);
    expect(find.text('歌曲 B'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-index-song-download-0')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('recent-index-playlist-p6')));
    await tester.pumpAndSettle();
    expect(openedPlaylists, ['p6']);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    // Right edge, swiping downwards this time.
    await _edgeDrag(tester, const Offset(494, 300), 70);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('recent-index-song-0')));
    await tester.pumpAndSettle();
    expect(openedSongs, ['entry-a']);

    // The close button still exits the full-screen panel.
    await _edgeDrag(tester, const Offset(494, 300), 70);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('recent-index-close')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('circle minus removes played and created playlist entries', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime(2026, 12, 15, 12);
    final playlists = [
      for (var index = 1; index <= 6; index++)
        LocalPlaylist(
          id: 'p$index',
          name: '歌单 $index',
          tracks: const [],
          createdAt: now.add(Duration(minutes: index)),
          updatedAt: now.add(Duration(minutes: index)),
        ),
    ];
    final prefs = await _prefsWith(
      playlists: playlists,
      playedPlaylists: const ['p2', 'p5'],
    );
    final opened = <String>[];
    await tester.pumpWidget(
      _app(
        prefs,
        const SizedBox.expand(),
        onPlaylist: (playlist) => opened.add(playlist.id),
      ),
    );
    await _edgeDrag(tester, const Offset(8, 600), -60);

    expect(find.byIcon(Icons.remove_circle_outline_rounded), findsNWidgets(8));

    // Removing a played playlist only clears the recent record.
    await tester.tap(
      find.byKey(const ValueKey('recent-index-played-playlist-remove-p2')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-played-playlist-p2')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('recent-index-played-playlist-p5')),
      findsOneWidget,
    );
    expect(opened, isEmpty);

    // The minus button deletes the created playlist from the library.
    await tester.tap(
      find.byKey(const ValueKey('recent-index-playlist-remove-p6')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-playlist-p6')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('recent-index-playlist-p1')),
      findsOneWidget,
    );
    expect(opened, isEmpty);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );

    final persistedPlayed =
        jsonDecode(prefs.getString(recentPlayedPlaylistsStorageKey)!) as List;
    expect(persistedPlayed.map((item) => item['id']), ['p5']);
    final storedPlaylists = prefs.getStringList(localPlaylistsStorageKey)!;
    final storedIds = [
      for (final item in storedPlaylists)
        ((jsonDecode(item) as Map)['id'] as String),
    ];
    expect(storedIds, ['p1', 'p2', 'p3', 'p4', 'p5']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('edge swipe wins over a scrollable at the edge, interior scrolls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        prefs,
        ListView.builder(
          controller: controller,
          itemExtent: 90,
          itemCount: 30,
          itemBuilder: (_, index) =>
              SizedBox(height: 90, child: Text('行 $index')),
        ),
      ),
    );

    // A drag starting in the middle scrolls normally and never opens the index.
    await tester.dragFrom(const Offset(250, 600), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    final before = controller.offset;
    await _edgeDrag(tester, const Offset(8, 600), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(controller.offset, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fast edge swipe that jumps past touch slop still opens', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        prefs,
        ListView.builder(
          controller: controller,
          itemExtent: 90,
          itemCount: 30,
          itemBuilder: (_, index) =>
              SizedBox(height: 90, child: Text('行 $index')),
        ),
      ),
    );

    // One large move event like a real finger flick: it exceeds both the drag
    // slop and the edge threshold on the same frame.
    final gesture = await tester.startGesture(
      const Offset(12, 500),
      pointer: 91,
    );
    await gesture.moveBy(const Offset(0, -42));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(controller.offset, 0);
  });

  testWidgets('diagonal edge swipe beats a nested list and horizontal pager', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final listController = ScrollController();
    final pageController = PageController();
    addTearDown(listController.dispose);
    addTearDown(pageController.dispose);
    await tester.pumpWidget(
      _app(
        prefs,
        PageView(
          controller: pageController,
          children: [
            ListView.builder(
              controller: listController,
              itemExtent: 90,
              itemCount: 30,
              itemBuilder: (_, index) =>
                  SizedBox(height: 90, child: Text('行 $index')),
            ),
            const SizedBox.expand(key: ValueKey('second-page')),
          ],
        ),
      ),
    );

    // Move diagonally (~45 degrees) from the edge. Both the inner vertical
    // list and outer horizontal pager are competing in the same arena.
    final gesture = await tester.startGesture(
      const Offset(8, 500),
      pointer: 92,
    );
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(5, -5));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(listController.offset, 0);
    expect(pageController.page, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('taps inside the edge strip still reach page controls', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    var taps = 0;
    await tester.pumpWidget(
      _app(
        prefs,
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 40,
            height: 80,
            child: GestureDetector(
              key: const ValueKey('edge-button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('edge-button')));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
  });

  testWidgets('system back closes the panel before leaving the page', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(_app(prefs, const SizedBox.expand()));
    await _edgeDrag(tester, const Offset(8, 400), -40);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
  });

  testWidgets('a lost horizontal edge gesture does not disable later swipes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(
      _app(
        prefs,
        PageView(
          children: const [
            SizedBox.expand(key: ValueKey('page-0')),
            SizedBox.expand(key: ValueKey('page-1')),
          ],
        ),
      ),
    );

    // A horizontal swipe from the edge is claimed by the PageView, which makes
    // the edge recognizer lose its arena for that pointer.
    await tester.dragFrom(const Offset(10, 400), const Offset(160, 0));
    await tester.pumpAndSettle();

    await _edgeDrag(tester, const Offset(10, 400), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('song download button downloads without opening the song', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith(songs: [_song('a', '歌曲 A')]);
    final opened = <String>[];
    final downloaded = <String>[];
    await tester.pumpWidget(
      _app(
        prefs,
        const SizedBox.expand(),
        onSong: (song) => opened.add(song.id),
        onDownload: (song) => downloaded.add(song.id),
      ),
    );
    await _edgeDrag(tester, const Offset(8, 400), -60);
    await tester.tap(
      find.byKey(const ValueKey('recent-index-song-download-0')),
    );
    await tester.pumpAndSettle();
    expect(downloaded, ['entry-a']);
    expect(opened, isEmpty);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('edge vertical swipe closes the open panel', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(_app(prefs, const SizedBox.expand()));

    await _edgeDrag(tester, const Offset(8, 300), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );

    // Swiping up or down on either edge closes the card directly.
    await _edgeDrag(tester, const Offset(20, 420), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    await _edgeDrag(tester, const Offset(480, 420), 60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    await _edgeDrag(tester, const Offset(480, 420), 60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent played online playlists are listed with snapshot data', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith(
      playedPlaylistSnapshots: const [
        RecentPlayedPlaylist(
          kind: RecentPlayedPlaylistKind.online,
          id: 'online-1',
          name: '在线最近歌单',
          sourceCode: 'tx',
          collectionKind: 'playlist',
          coverUrl: 'https://example.com/cover.jpg',
          trackCount: 18,
        ),
      ],
    );
    final opened = <String>[];
    await tester.pumpWidget(
      _app(
        prefs,
        const SizedBox.expand(),
        onOnlinePlaylist: (playlist) => opened.add(playlist.id),
      ),
    );
    await _edgeDrag(tester, const Offset(8, 400), -60);
    expect(find.text('在线最近歌单'), findsOneWidget);
    expect(find.text('18 首歌曲'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('recent-index-played-playlist-online-1')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('recent-index-played-playlist-online-1')),
    );
    await tester.pumpAndSettle();
    expect(opened, ['online-1']);
  });

  testWidgets('scrolling inside the panel forwards scroll notifications', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime(2026, 12, 15, 12);
    final prefs = await _prefsWith(
      playlists: [
        for (var i = 0; i < 5; i++)
          LocalPlaylist(
            id: 'p$i',
            name: '歌单 $i',
            tracks: const [],
            createdAt: now.add(Duration(minutes: i)),
            updatedAt: now.add(Duration(minutes: i)),
          ),
      ],
      playedPlaylistSnapshots: [
        for (var i = 0; i < 5; i++)
          RecentPlayedPlaylist(
            kind: RecentPlayedPlaylistKind.online,
            id: 'o$i',
            name: '在线歌单 $i',
            sourceCode: 'tx',
            collectionKind: 'playlist',
            trackCount: 10,
          ),
      ],
      songs: [for (var i = 0; i < 5; i++) _song('s$i', '歌曲 $i')],
    );
    final notifications = <String>[];
    await tester.pumpWidget(
      _app(
        prefs,
        const SizedBox.expand(),
        onScroll: (notification) {
          notifications.add(notification.runtimeType.toString());
          return false;
        },
      ),
    );
    await _edgeDrag(tester, const Offset(8, 400), -60);
    notifications.clear();

    // Drag in the middle of the panel, away from the edge strips.
    await tester.dragFrom(const Offset(250, 620), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(notifications, contains('ScrollUpdateNotification'));
    expect(notifications, contains('ScrollEndNotification'));
  });

  testWidgets('launcher navigation dismisses the recent index', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final actions = <LauncherAction>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: GestureLauncherScope(
              onAction: actions.add,
              child: const RecentIndexScope(child: SizedBox.expand()),
            ),
          ),
        ),
      ),
    );
    await _edgeDrag(tester, const Offset(8, 400), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );

    final left = await tester.startGesture(const Offset(150, 400), pointer: 61);
    final right = await tester.startGesture(
      const Offset(350, 400),
      pointer: 62,
    );
    await tester.pump();
    await left.moveBy(const Offset(-15, 0));
    await right.moveBy(const Offset(15, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await left.moveBy(const Offset(-12, 0));
    await right.moveBy(const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-search')).hitTestable(),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('launcher-card-search')));
    await tester.pumpAndSettle();
    expect(actions, [LauncherAction.search]);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tapping the paused current song in recent plays resumes playback',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final prefs = await _prefsWith(songs: [_song('a', '歌曲 A')]);
      final audioHandler = PlayerAudioHandler();
      addTearDown(audioHandler.disposeHandler);
      late _RecordingPlayerController controller;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: RecentIndexScope(child: SizedBox.expand()),
            ),
          ),
          GoRoute(
            path: '/player',
            builder: (context, state) =>
                const Scaffold(body: Text('player page')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            playerAudioHandlerProvider.overrideWithValue(audioHandler),
            playerControllerProvider.overrideWith(
              (ref) => controller = _RecordingPlayerController(ref),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(playerControllerProvider);
      controller.seedPausedTrack('tx:a:remote');
      await tester.pump();

      await _edgeDrag(tester, const Offset(8, 400), -60);
      await tester.tap(find.byKey(const ValueKey('recent-index-song-0')));
      await tester.pumpAndSettle();
      expect(controller.resumeCalls, 1);
      expect(controller.playedEntries, isEmpty);
      expect(find.text('player page'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
        findsNothing,
      );
    },
  );

  testWidgets('launcher current resumes a paused track and opens the player', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final audioHandler = PlayerAudioHandler();
    addTearDown(audioHandler.disposeHandler);
    late _RecordingPlayerController controller;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const GestureLauncherScope(
            child: Scaffold(body: SizedBox.expand()),
          ),
        ),
        GoRoute(
          path: '/player',
          builder: (context, state) =>
              const Scaffold(body: Text('player page')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          playerAudioHandlerProvider.overrideWithValue(audioHandler),
          playerControllerProvider.overrideWith(
            (ref) => controller = _RecordingPlayerController(ref),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    container.read(playerControllerProvider);
    controller.seedPausedTrack('tx:a:remote');
    await tester.pump();

    final left = await tester.startGesture(const Offset(150, 400), pointer: 61);
    final right = await tester.startGesture(
      const Offset(350, 400),
      pointer: 62,
    );
    await tester.pump();
    await left.moveBy(const Offset(-15, 0));
    await right.moveBy(const Offset(15, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await left.moveBy(const Offset(-12, 0));
    await right.moveBy(const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('launcher-card-current')).hitTestable(),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('launcher-card-current')));
    await tester.pumpAndSettle();
    expect(controller.resumeCalls, 1);
    expect(find.text('player page'), findsOneWidget);
  });

  testWidgets('horizontal edge drag does not open the index', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(_app(prefs, const SizedBox.expand()));

    final gesture = await tester.startGesture(
      const Offset(5, 400),
      pointer: 81,
    );
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(8, 1));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
  });

  testWidgets('dragging the scrollbar thumb at the edge does not open index', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        prefs,
        AppScrollbar(
          controller: controller,
          child: ListView.builder(
            controller: controller,
            itemExtent: 90,
            itemCount: 40,
            itemBuilder: (_, index) =>
                SizedBox(height: 90, child: Text('行 $index')),
          ),
        ),
      ),
    );

    // Scroll the list so the draggable scrollbar thumb is visible.
    final listGesture = await tester.startGesture(
      const Offset(250, 500),
      pointer: 101,
    );
    for (var i = 0; i < 10; i++) {
      await listGesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await listGesture.up();
    await tester.pump(const Duration(milliseconds: 50));
    final beforeThumbDrag = controller.offset;
    expect(beforeThumbDrag, greaterThan(0));

    // Put the finger on the thumb (x within the 48px edge strip) and drag
    // down; dragging the thumb down scrolls the list further.
    var thumbY = 0.0;
    for (var y = 0.0; y < 800; y += 1) {
      if (isPointerOverAppScrollbarThumb(
        Offset(488, y),
        PointerDeviceKind.touch,
      )) {
        thumbY = y + 18;
        break;
      }
    }
    expect(thumbY, greaterThan(0));
    final thumbGesture = await tester.startGesture(
      Offset(488, thumbY),
      pointer: 102,
    );
    for (var i = 0; i < 3; i++) {
      await thumbGesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await thumbGesture.up();
    await tester.pump(const Duration(milliseconds: 50));

    // The scrollbar handled the drag instead of the edge index opening.
    expect(controller.offset, greaterThan(beforeThumbDrag));
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    // Away from the thumb, the right edge swipe still opens the index.
    await _edgeDrag(tester, const Offset(488, 700), -40);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('horizontal swipe left or right closes the open panel', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(_app(prefs, const SizedBox.expand()));

    await _edgeDrag(tester, const Offset(8, 400), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    final panel = find.byKey(const ValueKey('recent-index-panel'));
    final initialX = tester.getRect(panel).left;
    final swipe = await tester.startGesture(const Offset(250, 600));
    await swipe.moveBy(const Offset(-24, 0));
    await tester.pump();
    await swipe.moveBy(const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(panel).left, lessThan(initialX - 1));
    await swipe.moveBy(const Offset(-100, 0));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    await _edgeDrag(tester, const Offset(8, 400), -60);
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    await tester.dragFrom(const Offset(250, 600), const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('edge drag steers the panel with the finger then snaps', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = await _prefsWith();
    await tester.pumpWidget(_app(prefs, const SizedBox.expand()));

    double panelSlide() {
      final translation = tester.widget<FractionalTranslation>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('recent-index-panel')),
              matching: find.byType(FractionalTranslation),
            )
            .first,
      );
      return translation.translation.dx;
    }

    // A slow, short drag moves the panel only part of the way in and does
    // not make it interactive before release.
    final start = await tester.startGesture(const Offset(8, 600), pointer: 61);
    for (var i = 0; i < 5; i++) {
      await start.moveBy(const Offset(0, -4));
      await tester.pump(const Duration(milliseconds: 40));
    }
    final mid = panelSlide();
    expect(mid, lessThan(0));
    expect(mid, greaterThan(-1.08));
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );
    await start.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsNothing,
    );

    // Dragging further keeps following until the finger is more than halfway
    // and the release settles open.
    final full = await tester.startGesture(const Offset(8, 600), pointer: 62);
    await full.moveBy(const Offset(0, -30));
    await tester.pump(const Duration(milliseconds: 16));
    final further = panelSlide();
    expect(further, greaterThan(mid));
    expect(further, lessThan(0));
    await full.moveBy(const Offset(0, -50));
    await tester.pump(const Duration(milliseconds: 16));
    final max = panelSlide();
    expect(max, greaterThan(further));
    expect(max, lessThanOrEqualTo(0));
    await full.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recent-index-panel')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

class _RecordingPlayerController extends PlayerController {
  _RecordingPlayerController(super.ref);

  int resumeCalls = 0;
  final playedEntries = <String>[];

  void seedPausedTrack(String id) {
    state = PlayerState(
      track: PlayerTrack(
        id: id,
        kind: PlayerTrackKind.remote,
        title: '歌曲 A',
        artist: '歌手',
        album: '专辑',
        sourceLabel: 'test',
        qualityLabel: 'k320',
      ),
      playing: false,
      duration: const Duration(minutes: 3),
    );
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
    if (mounted) state = state.copyWith(playing: true);
  }

  @override
  Future<void> playSingleQueueEntry(DownloadHistoryEntry entry) async {
    playedEntries.add(entry.id);
    if (mounted) state = state.copyWith(playing: true);
  }
}
