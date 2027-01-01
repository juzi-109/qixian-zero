import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The player's quick-action ("zero") mode.
///
/// Tapping the floating brand word in the progress-time row swaps four existing
/// slots into quick entries and reveals a page-specific action. The flag is
/// shared by the transport bar and all three player pages, so swiping between
/// them keeps the mode.
final zeroQuickModeProvider = StateProvider<bool>((_) => false);

enum PlayerPagerPage { queue, cover, lyrics }

class PlayerPagerJump {
  PlayerPagerJump(this.page, this.token);

  final PlayerPagerPage page;
  final int token;
}

/// Direct page jump for the quick entries (left → cover, right → lyrics).
///
/// The transport bar and the pager live in different subtrees, so the request
/// travels through this counter: the pager watches it and slides to `page` when
/// a new token arrives. Unlike the launcher request it is not gated on the
/// player having just been opened, so it also works while the track is paused.
final playerPagerJumpProvider = StateProvider<PlayerPagerJump?>((_) => null);

int _nextPagerJumpToken = 0;

PlayerPagerJump nextPlayerPagerJump(PlayerPagerPage page) =>
    PlayerPagerJump(page, ++_nextPagerJumpToken);

/// Live lyric typography preview while a quick-mode slider is being dragged.
///
/// The lyrics read their weight and size from the persisted settings, but they
/// honour this override when it is set, so dragging shows the real result on
/// the lyrics instead of only moving a thumb. Null means "use settings".
final lyricFontPreviewProvider = StateProvider<({double weight, double size})?>(
  (_) => null,
);
