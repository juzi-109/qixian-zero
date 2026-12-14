import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/features/player/recent_playlist_store.dart';

RecentPlayedPlaylist _local(String id) {
  return RecentPlayedPlaylist(
    kind: RecentPlayedPlaylistKind.local,
    id: id,
    name: '歌单 $id',
    trackCount: 3,
  );
}

void main() {
  test('keeps the latest five played playlists without duplicates', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = RecentPlayedPlaylistStore(prefs);

    for (final id in ['p1', 'p2', 'p3', 'p4', 'p5', 'p6']) {
      await store.record(_local(id));
    }
    expect(store.read().map((item) => item.id), ['p6', 'p5', 'p4', 'p3', 'p2']);

    await store.record(_local('p3'));
    expect(store.read().map((item) => item.id), ['p3', 'p6', 'p5', 'p4', 'p2']);

    final persisted = prefs.getString(recentPlayedPlaylistsStorageKey);
    final decoded = jsonDecode(persisted!) as List;
    expect(decoded.first['id'], 'p3');
    expect(decoded.first['name'], '歌单 p3');
  });

  test('reads legacy id lists and mixed snapshots', () async {
    SharedPreferences.setMockInitialValues({
      recentPlayedPlaylistsStorageKey: jsonEncode([
        'p1',
        7,
        ' ',
        'p2',
        {
          'kind': 'online',
          'id': 'o1',
          'name': '在线歌单',
          'source': 'tx',
          'collectionKind': 'playlist',
          'coverUrl': 'https://example.com/cover.jpg',
          'trackCount': 12,
        },
        'p1',
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    final store = RecentPlayedPlaylistStore(prefs);
    final items = store.read();
    expect(items.map((item) => item.key), [
      'local:p1',
      'local:p2',
      'online:playlist:tx:o1',
    ]);
    expect(items.last.name, '在线歌单');
    expect(items.last.coverUrl, 'https://example.com/cover.jpg');
    expect(items.last.trackCount, 12);
    expect(
      await store.record(
        const RecentPlayedPlaylist(
          kind: RecentPlayedPlaylistKind.local,
          id: ' ',
        ),
      ),
      hasLength(3),
    );
  });

  test('removes a played playlist and persists the new order', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = RecentPlayedPlaylistStore(prefs);

    await store.record(_local('p1'));
    const online = RecentPlayedPlaylist(
      kind: RecentPlayedPlaylistKind.online,
      id: 'o1',
      name: '在线歌单',
      sourceCode: 'tx',
      collectionKind: 'playlist',
      trackCount: 8,
    );
    await store.record(online);
    await store.record(_local('p2'));

    final removed = await store.remove(online);
    expect(removed.map((item) => item.id), ['p2', 'p1']);
    expect(store.read().map((item) => item.id), ['p2', 'p1']);

    final persisted =
        jsonDecode(prefs.getString(recentPlayedPlaylistsStorageKey)!) as List;
    expect(persisted.map((item) => item['id']), ['p2', 'p1']);

    final unchanged = await store.remove(_local('missing'));
    expect(unchanged.map((item) => item.id), ['p2', 'p1']);
  });

  test('records online collection snapshots with stable keys', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = RecentPlayedPlaylistStore(prefs);
    const snapshot = RecentPlayedPlaylist(
      kind: RecentPlayedPlaylistKind.online,
      id: '123',
      name: '在线歌单',
      sourceCode: 'wy',
      collectionKind: 'playlist',
      trackCount: 20,
    );
    await store.record(snapshot);
    final items = store.read();
    expect(items.single.key, 'online:playlist:wy:123');
    expect(items.single.name, '在线歌单');
  });
}
