import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/storage/settings_store.dart';
import '../playlists/playlist_models.dart';

const String recentPlayedPlaylistsStorageKey = 'recent_played_playlists_v1';
const int recentPlayedPlaylistsLimit = 5;

enum RecentPlayedPlaylistKind { local, online }

/// A self-contained snapshot of a played playlist so the recent index still
/// works for online collections that were never saved locally.
@immutable
class RecentPlayedPlaylist {
  const RecentPlayedPlaylist({
    required this.kind,
    required this.id,
    this.name = '',
    this.coverUrl,
    this.trackCount = 0,
    this.sourceCode,
    this.collectionKind = 'playlist',
  });

  final RecentPlayedPlaylistKind kind;
  final String id;
  final String name;
  final String? coverUrl;
  final int trackCount;
  final String? sourceCode;
  final String collectionKind;

  bool get isLocal => kind == RecentPlayedPlaylistKind.local;

  String get key {
    if (isLocal) return 'local:$id';
    final source = (sourceCode ?? '').trim();
    return 'online:$collectionKind:$source:$id';
  }

  factory RecentPlayedPlaylist.fromLocal(LocalPlaylist playlist) {
    String? cover = playlist.coverUrl?.trim();
    if (cover == null || cover.isEmpty) {
      for (final track in playlist.tracks) {
        final pic = track.picUrl?.trim();
        if (pic != null && pic.isNotEmpty) {
          cover = pic;
          break;
        }
      }
    }
    return RecentPlayedPlaylist(
      kind: RecentPlayedPlaylistKind.local,
      id: playlist.id,
      name: playlist.name,
      coverUrl: cover,
      trackCount: playlist.tracks.length,
    );
  }

  factory RecentPlayedPlaylist.online({
    required String sourceCode,
    required String id,
    required String name,
    String? coverUrl,
    int trackCount = 0,
    String collectionKind = 'playlist',
  }) {
    return RecentPlayedPlaylist(
      kind: RecentPlayedPlaylistKind.online,
      id: id.trim(),
      name: name.trim(),
      coverUrl: coverUrl?.trim(),
      trackCount: trackCount,
      sourceCode: sourceCode.trim(),
      collectionKind: collectionKind,
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'id': id,
    'name': name,
    if (coverUrl != null && coverUrl!.isNotEmpty) 'coverUrl': coverUrl,
    'trackCount': trackCount,
    if (sourceCode != null && sourceCode!.isNotEmpty) 'source': sourceCode,
    if (!isLocal) 'collectionKind': collectionKind,
  };

  static RecentPlayedPlaylist? tryFromJson(Object? value) {
    final map = _mapOrNull(value);
    if (map == null) return null;
    final id = (map['id'] is String ? map['id'] as String : '').trim();
    if (id.isEmpty) return null;
    final rawKind = map['kind'];
    final kind = rawKind == RecentPlayedPlaylistKind.online.name
        ? RecentPlayedPlaylistKind.online
        : RecentPlayedPlaylistKind.local;
    final source = (map['source'] is String ? map['source'] as String : '')
        .trim();
    final collectionKind =
        (map['collectionKind'] is String ? map['collectionKind'] as String : '')
            .trim();
    if (kind == RecentPlayedPlaylistKind.online &&
        (source.isEmpty || collectionKind.isEmpty)) {
      return null;
    }
    final name = map['name'] is String ? map['name'] as String : '';
    final cover = map['coverUrl'] is String ? map['coverUrl'] as String : null;
    final trackCount = map['trackCount'];
    return RecentPlayedPlaylist(
      kind: kind,
      id: id,
      name: name.trim(),
      coverUrl: cover?.trim(),
      trackCount: trackCount is int && trackCount > 0 ? trackCount : 0,
      sourceCode: source.isEmpty ? null : source,
      collectionKind: collectionKind.isEmpty ? 'playlist' : collectionKind,
    );
  }

  static RecentPlayedPlaylist legacyLocal(String id) {
    return RecentPlayedPlaylist(
      kind: RecentPlayedPlaylistKind.local,
      id: id.trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentPlayedPlaylist &&
      other.kind == kind &&
      other.id == id &&
      other.name == name &&
      other.coverUrl == coverUrl &&
      other.trackCount == trackCount &&
      other.sourceCode == sourceCode &&
      other.collectionKind == collectionKind;

  @override
  int get hashCode => Object.hash(
    kind,
    id,
    name,
    coverUrl,
    trackCount,
    sourceCode,
    collectionKind,
  );
}

/// Remembers the most recently played playlists, newest first.
class RecentPlayedPlaylistStore {
  const RecentPlayedPlaylistStore(this._prefs);

  final SharedPreferences _prefs;

  List<RecentPlayedPlaylist> read() {
    try {
      final raw = _prefs.getString(recentPlayedPlaylistsStorageKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <RecentPlayedPlaylist>[];
      final seen = <String>{};
      for (final item in decoded) {
        RecentPlayedPlaylist? entry;
        if (item is String) {
          // build40 及更早版本只保存本地歌单 id。
          final id = item.trim();
          if (id.isNotEmpty) entry = RecentPlayedPlaylist.legacyLocal(id);
        } else {
          entry = RecentPlayedPlaylist.tryFromJson(item);
        }
        if (entry == null) continue;
        if (!seen.add(entry.key)) continue;
        result.add(entry);
        if (result.length >= recentPlayedPlaylistsLimit) break;
      }
      return List<RecentPlayedPlaylist>.unmodifiable(result);
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecentPlayedPlaylist>> record(
    RecentPlayedPlaylist playlist,
  ) async {
    if (playlist.id.trim().isEmpty) return read();
    final current = read();
    final next = <RecentPlayedPlaylist>[
      playlist,
      for (final item in current)
        if (item.key != playlist.key) item,
    ].take(recentPlayedPlaylistsLimit).toList(growable: false);
    if (_sameOrder(current, next)) return current;
    await _prefs.setString(
      recentPlayedPlaylistsStorageKey,
      jsonEncode([for (final item in next) item.toJson()]),
    );
    return List<RecentPlayedPlaylist>.unmodifiable(next);
  }

  Future<List<RecentPlayedPlaylist>> remove(
    RecentPlayedPlaylist playlist,
  ) async {
    final current = read();
    final next = current
        .where((item) => item.key != playlist.key)
        .toList(growable: false);
    if (next.length == current.length) return current;
    await _prefs.setString(
      recentPlayedPlaylistsStorageKey,
      jsonEncode([for (final item in next) item.toJson()]),
    );
    return List<RecentPlayedPlaylist>.unmodifiable(next);
  }

  bool _sameOrder(List<RecentPlayedPlaylist> a, List<RecentPlayedPlaylist> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}

class RecentPlayedPlaylistsNotifier
    extends Notifier<List<RecentPlayedPlaylist>> {
  late RecentPlayedPlaylistStore _store;

  @override
  List<RecentPlayedPlaylist> build() {
    _store = RecentPlayedPlaylistStore(ref.read(sharedPreferencesProvider));
    return _store.read();
  }

  Future<void> record(RecentPlayedPlaylist playlist) async {
    final next = await _store.record(playlist);
    if (_same(next, state)) return;
    state = next;
  }

  Future<void> recordLocal(LocalPlaylist playlist) {
    return record(RecentPlayedPlaylist.fromLocal(playlist));
  }

  Future<void> remove(RecentPlayedPlaylist playlist) async {
    final next = await _store.remove(playlist);
    if (_same(next, state)) return;
    state = next;
  }

  bool _same(List<RecentPlayedPlaylist> a, List<RecentPlayedPlaylist> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}

final recentPlayedPlaylistsProvider =
    NotifierProvider<RecentPlayedPlaylistsNotifier, List<RecentPlayedPlaylist>>(
      RecentPlayedPlaylistsNotifier.new,
    );

Map<String, dynamic>? _mapOrNull(Object? value) {
  if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
  if (value is Map) {
    try {
      return Map<String, dynamic>.from(value);
    } catch (_) {
      return null;
    }
  }
  return null;
}
