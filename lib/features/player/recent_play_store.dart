import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models/enums.dart';
import '../../core/storage/settings_store.dart';
import '../downloads/download_history_store.dart';

const String recentPlaysStorageKey = 'recent_played_songs_v1';
const int recentPlaysLimit = 5;

/// Stable identity used to merge repeated plays of the same song.
String recentPlayIdentity(DownloadHistoryEntry entry) {
  final source = entry.sourceCode.trim();
  final musicId = entry.musicId.trim();
  if (source.isNotEmpty &&
      source != MusicSource.all.code &&
      musicId.isNotEmpty) {
    return 'music:$source:$musicId';
  }
  final path = entry.savedPath?.trim();
  if (path != null && path.isNotEmpty) return 'file:$path';
  if (musicId.isNotEmpty) return 'music:$source:$musicId';
  return 'id:${entry.id}';
}

class RecentPlayStore {
  const RecentPlayStore(this._prefs);

  final SharedPreferences _prefs;

  List<DownloadHistoryEntry> read() {
    try {
      final raw = _prefs.getString(recentPlaysStorageKey);
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final result = <DownloadHistoryEntry>[];
      final seen = <String>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        final entry = DownloadHistoryEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry.id.trim().isEmpty) continue;
        if (!seen.add(recentPlayIdentity(entry))) continue;
        result.add(entry);
        if (result.length >= recentPlaysLimit) break;
      }
      return List<DownloadHistoryEntry>.unmodifiable(result);
    } catch (_) {
      return const [];
    }
  }

  Future<List<DownloadHistoryEntry>> record(DownloadHistoryEntry entry) async {
    if (!entry.isCompleted) return read();
    final current = read();
    final key = recentPlayIdentity(entry);
    if (current.isNotEmpty && recentPlayIdentity(current.first) == key) {
      return current;
    }
    final next = <DownloadHistoryEntry>[
      entry,
      for (final item in current)
        if (recentPlayIdentity(item) != key) item,
    ].take(recentPlaysLimit).toList(growable: false);
    await _prefs.setString(
      recentPlaysStorageKey,
      jsonEncode([for (final item in next) item.toJson()]),
    );
    return List<DownloadHistoryEntry>.unmodifiable(next);
  }
}

class RecentPlaysNotifier extends Notifier<List<DownloadHistoryEntry>> {
  late RecentPlayStore _store;

  @override
  List<DownloadHistoryEntry> build() {
    _store = RecentPlayStore(ref.read(sharedPreferencesProvider));
    return _store.read();
  }

  Future<void> record(DownloadHistoryEntry entry) async {
    final next = await _store.record(entry);
    if (next.length == state.length) {
      var same = true;
      for (var index = 0; index < next.length; index++) {
        if (recentPlayIdentity(next[index]) !=
            recentPlayIdentity(state[index])) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    state = next;
  }
}

final recentPlaysProvider =
    NotifierProvider<RecentPlaysNotifier, List<DownloadHistoryEntry>>(
      RecentPlaysNotifier.new,
    );
