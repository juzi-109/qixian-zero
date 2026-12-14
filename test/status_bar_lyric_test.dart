import 'package:flutter_test/flutter_test.dart';

import 'package:cy_shine_music/core/models/lyric_info.dart';
import 'package:cy_shine_music/features/player/lyric_parser.dart';
import 'package:cy_shine_music/features/player/status_bar_lyric.dart';

void main() {
  KaraokeLyrics parseWordLyric() => KaraokeLyricsParser.parse(
    const LyricInfo(
      lyric: '[00:10.000]七里香\n[00:12.000]窗外的麻雀',
      tlyric:
          '[00:10.040]Common jasmine orange\n[00:12.000]The sparrow outside',
      rlyric: '[00:10.000]qi li xiang\n[00:12.000]chuang wai de ma que',
      lxlyric:
          '[00:10.000]<0,300>七<300,400>里<700,500>香\n'
          '[00:12.000]<0,400>窗<400,300>外<700,400>的<1100,300>麻<1400,300>雀',
    ),
  );

  String? next(
    StatusBarLyricCoordinator coordinator, {
    bool enabled = true,
    bool playing = true,
    bool loading = false,
    bool buffering = false,
    bool completed = false,
    bool hasTrack = true,
    KaraokeLyrics? lyrics,
    Duration position = const Duration(seconds: 10),
    bool force = false,
  }) => coordinator.next(
    enabled: enabled,
    playing: playing,
    loading: loading,
    buffering: buffering,
    completed: completed,
    hasTrack: hasTrack,
    lyrics: lyrics ?? parseWordLyric(),
    position: position,
    force: force,
  );

  test('publishes only original text for word-timed lyrics', () {
    final lyrics = parseWordLyric();
    final line = lyrics.lines.first;
    expect(line.text, '七里香');
    expect(line.translation, 'Common jasmine orange');
    expect(line.roman, 'qi li xiang');
    expect(line.hasWordTiming, isTrue);

    final coordinator = StatusBarLyricCoordinator();
    final text = next(coordinator, lyrics: lyrics);
    expect(text, '七里香');
    expect(text, isNot(contains('Common jasmine')));
    expect(text, isNot(contains('qi li xiang')));
  });

  test('follows the active line and suppresses duplicate updates', () {
    final coordinator = StatusBarLyricCoordinator();
    expect(next(coordinator), '七里香');
    expect(
      next(coordinator, position: const Duration(milliseconds: 10500)),
      isNull,
    );
    expect(next(coordinator, position: const Duration(seconds: 12)), '窗外的麻雀');
    expect(next(coordinator, position: const Duration(seconds: 13)), isNull);
  });

  test('clears when paused and republishes when playback resumes', () {
    final coordinator = StatusBarLyricCoordinator();
    expect(next(coordinator), '七里香');
    expect(next(coordinator, playing: false), '');
    expect(next(coordinator, playing: false), isNull);
    expect(next(coordinator), '七里香');
  });

  test('clears when disabled, loading, buffering, completed or empty', () {
    final coordinator = StatusBarLyricCoordinator();
    expect(next(coordinator), '七里香');
    expect(next(coordinator, enabled: false, force: true), '');
    expect(next(coordinator), '七里香');
    expect(next(coordinator, loading: true), '');
    expect(next(coordinator), '七里香');
    expect(next(coordinator, buffering: true), '');
    expect(next(coordinator), '七里香');
    expect(next(coordinator, completed: true), '');
    expect(next(coordinator), '七里香');
    expect(next(coordinator, hasTrack: false), '');
    expect(next(coordinator), '七里香');
    expect(next(coordinator, lyrics: const KaraokeLyrics([])), '');
  });

  test('embedded lyrics also expose only the original line', () {
    final lyrics = KaraokeLyricsParser.parseEmbedded(
      '[00:10.000]<00:10.000>七<00:10.300>里<00:10.700>香<00:11.200>\n'
      '\n'
      '[00:10.000]Common jasmine orange\n'
      '\n'
      '[00:10.000]qi li xiang',
    );
    final coordinator = StatusBarLyricCoordinator();
    final text = next(coordinator, lyrics: lyrics);
    expect(text, '七里香');
    expect(text, isNot(contains('Common jasmine')));
    expect(text, isNot(contains('qi li xiang')));
  });
}
