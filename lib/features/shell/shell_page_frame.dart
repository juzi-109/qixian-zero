import '../../theme/app_theme.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shell_route_utils.dart';
import 'widgets/shell_header.dart';
import 'widgets/scrolling_page_header.dart';

/// Each retained route owns its header, so changing tabs cannot resize another
/// tab's scroll viewport and clamp its saved position.
class ShellPageFrame extends ConsumerWidget {
  const ShellPageFrame({
    super.key,
    required this.location,
    required this.playlistBackLocation,
    required this.child,
  });

  final String location;
  final String playlistBackLocation;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Floating controls own their system inset. The page can draw to the
    // screen edge; ShellBottomArea pads scrollables to clear those controls.
    //
    // The native navigation bar is painted over the page instead of reserving
    // a blank strip: with a reserved strip the page kept a solid block below
    // its content, and hiding the bar on scroll left that block behind as a
    // visible slab. Pages now draw to the bottom edge and their scrollables
    // reserve the full control height in their trailing padding instead.
    final hidesHeader =
        isDiscoveryLocation(location) ||
        isImmersivePlaylistDetailLocation(location);
    return ColoredBox(
      color: location.startsWith('/settings')
          ? Theme.of(context).colorScheme.appSettingsSurface
          : Colors.transparent,
      child: hidesHeader
          ? child
          : ScrollingPageHeader(
              key: ValueKey(location),
              topInset: MediaQuery.viewPaddingOf(context).top + 72,
              headerBuilder: (context, offset) => ShellHeader(
                location: location,
                playlistBackLocation: playlistBackLocation,
                scrollOffset: offset,
                floating: true,
              ),
              child: child,
            ),
    );
  }
}
