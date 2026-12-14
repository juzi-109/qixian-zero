import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class SearchToolbarState {
  const SearchToolbarState({
    this.visible = false,
    this.page = 1,
    this.canPrev = false,
    this.canNext = false,
    this.loading = false,
    this.onPrev,
    this.onNext,
    this.onCloseSearch,
  });

  final bool visible;
  final int page;
  final bool canPrev;
  final bool canNext;
  final bool loading;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onCloseSearch;
}

final searchToolbarStateProvider = StateProvider<SearchToolbarState>(
  (ref) => const SearchToolbarState(),
);

/// Monotonic request token used by global shortcuts to open the network
/// search view and raise the keyboard, even if the page is already mounted.
final searchLaunchRequestProvider = StateProvider<int>((ref) => 0);

/// Monotonic request token used by the shell toolbar to leave the discovery
/// search (results or open search view) when the discovery tab is tapped again.
final discoverySearchExitRequestProvider = StateProvider<int>((ref) => 0);
