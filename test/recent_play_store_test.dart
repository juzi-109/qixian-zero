import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cy_shine_music/core/models/enums.dart';
import 'package:cy_shine_music/features/downloads/download_history_entry.dart';
import 'package:cy_shine_music/features/player/recent_play_store.dart';

DownloadHistoryEntry _entry(
  String musicId, {
  String? path,
  String name = 'song',
}) {
  return DownloadHistoryEntry(
    id: 'entry-$musicId',
    musicId: musicId,
    name: '$name $musicId',
    singer: 'singer',
    albumName: 'album',
    sourceCode: MusicSource.tx.code,
    qualityCode: Quality.k320.code,
    status: DownloadHistoryStatus.completed,
    createdAt: DateTime(2026, 12, 15),
    savedPath: path,
    picUrl: 'https://example.com/$musicId.jpg',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keeps the latest five unique songs with most recent first', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = RecentPlayStore(prefs);

    expect(store.read(), isEmpty);
    for (var index = 1; index <= 6; index++) {
      await store.record(_entry('$index'));
    }
    var items = store.read();
    expect(items.map((e) => e.musicId), ['6', '5', '4', '3', '2']);

    // Replaying an older song moves it to the front without duplicating it.
    await store.record(_entry('4'));
    items = store.read();
    expect(items.map((e) => e.musicId), ['4', '6', '5', '3', '2']);

    // Replaying the most recent song keeps the list untouched.
    await store.record(_entry('4'));
    expect(store.read().map((e) => e.musicId), ['4', '6', '5', '3', '2']);

    final restored = RecentPlayStore(prefs).read();
    expect(restored.map((e) => e.musicId), ['4', '6', '5', '3', '2']);
  });

  test(
    'local file path is used as identity when there is no remote id',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = RecentPlayStore(prefs);
      final local = DownloadHistoryEntry(
        id: 'local-1',
        musicId: '',
        name: '本地歌曲',
        singer: '歌手',
        albumName: '',
        sourceCode: MusicSource.all.code,
        qualityCode: Quality.flac.code,
        status: DownloadHistoryStatus.completed,
        createdAt: DateTime(2026, 12, 15),
        savedPath: '/music/a.flac',
      );
      await store.record(local);
      await store.record(
        DownloadHistoryEntry(
          id: 'local-2',
          musicId: '',
          name: '本地歌曲',
          singer: '歌手',
          albumName: '',
          sourceCode: MusicSource.all.code,
          qualityCode: Quality.flac.code,
          status: DownloadHistoryStatus.completed,
          createdAt: DateTime(2026, 12, 15),
          savedPath: '/music/a.flac',
        ),
      );
      expect(store.read(), hasLength(1));
      expect(store.read().single.savedPath, '/music/a.flac');
    },
  );

  test('ignores corrupted storage rows but keeps valid ones', () async {
    SharedPreferences.setMockInitialValues({
      recentPlaysStorageKey: jsonEncode([
        'broken',
        <String, dynamic>{},
        _entry('9').toJson(),
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    final items = RecentPlayStore(prefs).read();
    expect(items, hasLength(1));
    expect(items.single.musicId, '9');
  });
}
