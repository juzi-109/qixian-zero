import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Logical pages in the player's three-page loop.
enum PlayerLaunchPage { queue, cover, lyrics }

class PlayerLaunchRequest {
  const PlayerLaunchRequest(this.page, this.token);

  final PlayerLaunchPage page;
  final int token;
}

final playerLaunchRequestProvider = StateProvider<PlayerLaunchRequest?>(
  (_) => null,
);

int _nextPlayerLaunchToken = 0;

PlayerLaunchRequest nextPlayerLaunchRequest(PlayerLaunchPage page) {
  return PlayerLaunchRequest(page, ++_nextPlayerLaunchToken);
}
