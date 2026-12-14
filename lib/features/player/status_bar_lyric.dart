import 'lyric_parser.dart';

/// Coordinates the single-line original lyric shown in the system status bar.
///
/// The coordinator deliberately uses only [KaraokeLyricLine.text]; translation
/// and romanization tracks stay in the in-app lyric view. It also suppresses
/// duplicate publishes and clears the status bar whenever playback pauses,
/// stops, or has no lyric line to show.
class StatusBarLyricCoordinator {
  String? _lastText;

  void reset() => _lastText = null;

  String? next({
    required bool enabled,
    required bool playing,
    required bool loading,
    required bool buffering,
    required bool completed,
    required bool hasTrack,
    required KaraokeLyrics lyrics,
    required Duration position,
    bool force = false,
  }) {
    var text = '';
    if (enabled &&
        playing &&
        !loading &&
        !buffering &&
        !completed &&
        hasTrack &&
        !lyrics.isEmpty) {
      final index = lyrics.activeIndex(position);
      if (index >= 0 && index < lyrics.lines.length) {
        // Original lyric only: never append translation or romanization.
        text = lyrics.lines[index].text
            .replaceAll(RegExp(r'[\r\n]+'), ' ')
            .trim();
      }
    }
    if (!force && text == _lastText) return null;
    _lastText = text;
    return text;
  }
}
