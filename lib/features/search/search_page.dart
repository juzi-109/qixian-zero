import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/material.dart' as material show SearchController;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/music_api.dart';
import '../../core/debug/debug_paint_guard.dart';
import '../../core/models/enums.dart';
import '../../core/models/music_info.dart';
import '../../core/storage/settings_store.dart';
import '../../core/ui/app_toast.dart';
import '../discovery/discovery_content.dart';
import '../music_sources/music_source_action_guard.dart';
import '../player/player_controller.dart';
import '../shell/shell_navigation.dart';
import '../../theme/app_motion.dart';
import '../playlists/playlist_models.dart';
import '../playlists/widgets/add_music_to_playlist.dart';
import '../shell/widgets/shell_header.dart';
import 'search_controller.dart';
import 'search_history_store.dart';
import 'search_toolbar_state.dart';
import 'widgets/quality_picker_sheet.dart';
import 'widgets/search_history_suggestions.dart';
import '../../core/models/search_category.dart';
import 'widgets/catalog_results.dart';
import 'widgets/search_field.dart';
import 'widgets/search_filters.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final material.SearchController _controller;
  late final ScrollController _resultsScrollController;
  Object? _tipRequest;
  Iterable<Widget> _lastSuggestionWidgets = const <Widget>[];
  AppToastHandle? _searchErrorToast;
  double _categoryDragDistance = 0;
  // 分类切换的进入方向：1 下一类（新内容从右滑入），-1 上一类（从左滑入）。
  // 供 TrackChangeSwitcher 用，让切分类有过渡感而不是瞬间闪现。
  Offset _categoryEnterOffset = const Offset(0.16, 0);
  SearchCategory? _lastBuiltCategory;

  @override
  void initState() {
    super.initState();
    _controller = material.SearchController();
    // Loading replaces the list. Each new result starts at the top instead of
    // restoring the previous list's PageStorage offset when it reattaches.
    _resultsScrollController = ScrollController(keepScrollOffset: false)
      ..addListener(_onResultsScroll);
    _controller.text = ref.read(searchControllerProvider).keyword;
    final launchRequest = ref.read(searchLaunchRequestProvider);
    if (launchRequest > 0) _openRequestedSearch(launchRequest);
  }

  void _openRequestedSearch(int request) {
    if (request == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isAttached) return;
      _controller.openView();
    });
  }

  @override
  void dispose() {
    _tipRequest = null;
    _dismissSearchErrorToast();
    _controller.dispose();
    _resultsScrollController
      ..removeListener(_onResultsScroll)
      ..dispose();
    super.dispose();
  }

  Future<Iterable<Widget>> _buildSuggestionTiles(
    BuildContext context,
    material.SearchController controller,
  ) async {
    final query = controller.text.trim();
    if (query.isEmpty) {
      _tipRequest = null;
      _lastSuggestionWidgets = [
        SearchHistorySuggestions(
          onSelected: (keyword) => _runSearch(keyword: keyword),
        ),
      ];
      return _lastSuggestionWidgets;
    }

    // Identity-only marker — the SDK fan-out can't really cancel, so we just
    // ignore the result if a newer keystroke has started another tip lookup.
    final request = Object();
    _tipRequest = request;
    try {
      final api = ref.read(musicApiProvider);
      final tips = await api.searchTip(
        keyword: query,
        source: _sourceForSearchRequest(ref.read(searchControllerProvider)),
      );
      if (!identical(request, _tipRequest) || query != controller.text.trim()) {
        return _lastSuggestionWidgets;
      }
      final seen = <String>{};
      final items = tips
          .map((tip) => tip.trim())
          .where((tip) => tip.isNotEmpty && seen.add(tip))
          .take(8)
          .map(
            (tip) => SearchSuggestionTile(
              text: tip,
              onTap: () {
                controller.closeView(tip);
                _runSearch(keyword: tip);
              },
              onComplete: () {
                controller.text = tip;
                controller.selection = TextSelection.collapsed(
                  offset: controller.text.length,
                );
              },
            ),
          )
          .toList(growable: false);
      _lastSuggestionWidgets = items;
      return items;
    } on DioException {
      return _lastSuggestionWidgets;
    }
  }

  Future<void> _runSearch({
    String? keyword,
    int page = 1,
    bool scrollToTopOnSuccess = true,
    bool recordHistory = true,
  }) async {
    DebugPaintGuard.disableNow();
    final query = (keyword ?? _controller.text).trim();
    if (query.isEmpty) {
      showAppToast(context, '请输入歌曲、歌手、歌单或专辑', type: AppToastType.warning);
      return;
    }
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    if (_controller.isAttached && _controller.isOpen) {
      _controller.closeView(query);
    }
    _dismissTransientRoutes();
    _releaseSearchFocus();

    if (recordHistory) {
      ref.read(searchHistoryProvider.notifier).add(query);
    }

    final requestedSource = _sourceForSearchRequest(
      ref.read(searchControllerProvider),
    );
    await ref
        .read(searchControllerProvider.notifier)
        .search(keyword: query, source: requestedSource, page: page);
    if (!scrollToTopOnSuccess || !mounted) return;

    final completedState = ref.read(searchControllerProvider);
    final response = completedState.response;
    final requestStillMatches =
        !completedState.loading &&
        completedState.error == null &&
        completedState.keyword == query &&
        completedState.source == requestedSource &&
        completedState.page == page &&
        response?.page == page;
    if (!requestStillMatches) return;

    _resetResultsScroll();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(searchLaunchRequestProvider, (_, request) {
      _openRequestedSearch(request);
    });
    ref.listen<int>(discoverySearchExitRequestProvider, (_, _) {
      _exitDiscoverySearchFromTab();
    });
    final state = ref.watch(searchControllerProvider);
    _syncCategoryDirection(state.category);
    final platformButtonOnLeft = ref.watch(
      settingsProvider.select((settings) => settings.platformButtonOnLeft),
    );

    ref.listen<Set<MusicSource>>(effectiveSearchSourcesProvider, (
      previous,
      next,
    ) {
      _tipRequest = null;
      _lastSuggestionWidgets = const <Widget>[];
    });

    ref.listen<SearchState>(
      searchControllerProvider,
      _handleSearchStateChanged,
    );

    _syncToolbarState(state);

    return Scaffold(
      body: RepaintBoundary(
        child: Column(
          children: [
            // 首页自绘「发现」标题（AppShell 对发现区路由不占顶栏空间），
            // 打开歌单/榜单详情时导航器高度不变，容器变换才不会跳动。
            ShellSectionHeader(
              title: state.isSearchActive ? '搜索' : '发现',
              compact: true,
              fontSize: 22,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
              child: Row(
                children: [
                  if (platformButtonOnLeft) ...[
                    const SearchPlatformMenu(
                      key: ValueKey('search-platform-menu-slot'),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    key: const ValueKey('search-input-slot'),
                    child: NativeSearchField(
                      controller: _controller,
                      onSubmitted: (v) => _runSearch(keyword: v),
                      loading: state.loading,
                      suggestionsBuilder: _buildSuggestionTiles,
                      onClear: _returnToDiscovery,
                    ),
                  ),
                  if (!platformButtonOnLeft) ...[
                    const SizedBox(width: 10),
                    const SearchPlatformMenu(
                      key: ValueKey('search-platform-menu-slot'),
                    ),
                  ],
                ],
              ),
            ),
            if (state.isSearchActive) ...[
              const SearchCategoryTabs(),
              const SizedBox(height: 4),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) => _categoryDragDistance = 0,
                  onHorizontalDragUpdate: (details) =>
                      _categoryDragDistance += details.primaryDelta ?? 0,
                  onHorizontalDragEnd: (details) {
                    final signedDistance = _categoryDragDistance;
                    final distance = signedDistance.abs();
                    final primaryVelocity = details.primaryVelocity ?? 0;
                    final velocity = primaryVelocity.abs();
                    _categoryDragDistance = 0;
                    if (distance < 42 && velocity < 420) return;
                    final direction = velocity > 0
                        ? (primaryVelocity < 0 ? 1 : -1)
                        : (signedDistance < 0 ? 1 : -1);
                    _switchCategory(direction);
                  },
                  // Only the incoming page animates; the outgoing one is
                  // dropped immediately. Two overlapping CatalogResults would
                  // attach the shared ScrollController twice and crash, so we
                  // deliberately avoid a stacked two-child switcher here.
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : AppMotion.medium,
                    switchInCurve: AppMotion.emphasizedDecelerate,
                    layoutBuilder: (currentChild, _) =>
                        currentChild ?? const SizedBox.shrink(),
                    transitionBuilder: (child, animation) => SlideTransition(
                      position: Tween<Offset>(
                        begin: _categoryEnterOffset,
                        end: Offset.zero,
                      ).animate(animation),
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                    child: CatalogResults(
                      key: ValueKey(
                        '${state.category.name}:${state.keyword}:${state.source.code}',
                      ),
                      state: state,
                      scrollController: _resultsScrollController,
                      onDownload: _openPicker,
                      onPlay: _play,
                      onAddToPlaylist: _selectPlaylistForMusic,
                    ),
                  ),
                ),
              ),
            ] else
              const Expanded(child: DiscoveryContent()),
          ],
        ),
      ),
    );
  }

  void _onResultsScroll() {
    if (!_resultsScrollController.hasClients) return;
    if (_resultsScrollController.position.extentAfter > 600) return;
    final state = ref.read(searchControllerProvider);
    if (state.category != SearchCategory.all) {
      unawaited(ref.read(searchControllerProvider.notifier).loadMore());
    }
  }

  void _switchCategory(int direction) {
    final current = ref.read(searchControllerProvider).category;
    final categories = SearchCategory.values;
    final index = (categories.indexOf(current) + direction) % categories.length;
    ref.read(searchControllerProvider.notifier).setCategory(categories[index]);
  }

  /// 依据本次 build 的分类相对上次的变化推断进入方向，手势和点 tab 都覆盖。
  void _syncCategoryDirection(SearchCategory current) {
    final previous = _lastBuiltCategory;
    if (previous == null || previous == current) {
      _lastBuiltCategory = current;
      return;
    }
    final categories = SearchCategory.values;
    final from = categories.indexOf(previous);
    final to = categories.indexOf(current);
    final forward = (to - from + categories.length) % categories.length;
    _categoryEnterOffset = Offset(
      (forward <= categories.length ~/ 2 ? 1 : -1) * 0.16,
      0,
    );
    _lastBuiltCategory = current;
  }

  Future<void> _openPicker(MusicInfo music) async {
    await showQualityPickerSheet(context, music);
  }

  Future<void> _play(MusicInfo music) async {
    final replaceQueue = ref.read(settingsProvider).replaceQueueOnSearchPlay;
    // Capture the visible page before awaiting the source check, since a new
    // search or page change may replace the results while it is pending.
    final results = List<MusicInfo>.of(
      ref.read(searchControllerProvider).response?.list ?? [music],
    );
    final available = await ensureOnlineMusicSourcesAvailable(context, [
      music.source,
    ]);
    if (!available || !mounted) return;
    final entry = PlaylistTrack.fromMusicInfo(
      music,
    ).toQueueEntry(playlistId: 'search');
    if (entry == null) return;
    openPlayer(context, returnLocation: '/');
    final player = ref.read(playerControllerProvider.notifier);
    if (!replaceQueue) {
      await player.playSingleQueueEntry(entry);
      return;
    }
    // Queue only metadata. The player resolves the selected song now and
    // fetches other playback URLs only when those songs are played.
    final queue = [
      for (final result in results)
        ?PlaylistTrack.fromMusicInfo(result).toQueueEntry(playlistId: 'search'),
    ];
    await player.playFromPlaylistQueue(entry, queue);
  }

  Future<void> _selectPlaylistForMusic(MusicInfo music) =>
      showAddMusicToPlaylist(context, ref, music);

  void _returnToDiscovery() {
    _controller.clear();
    if (_controller.isAttached && _controller.isOpen) {
      _controller.closeView('');
    }
    _tipRequest = null;
    _lastSuggestionWidgets = const <Widget>[];
    _dismissSearchErrorToast();
    ref.read(searchControllerProvider.notifier).resetToDiscovery();
    _releaseSearchFocus();
  }

  /// Tapping the discovery tab while already on it leaves search. If only the
  /// search view overlay is open (no results yet), just dismiss the overlay;
  /// otherwise clear the active search and return to discovery content.
  void _exitDiscoverySearchFromTab() {
    if (!mounted) return;
    final active = ref.read(searchControllerProvider).isSearchActive;
    if (!active) {
      if (_controller.isAttached && _controller.isOpen) {
        _controller.closeView(_controller.text);
        _releaseSearchFocus();
      }
      return;
    }
    _returnToDiscovery();
  }

  void _syncToolbarState(SearchState state) {
    if (!TickerMode.valuesOf(context).enabled ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final response = state.response;
    final hasResults =
        state.category != SearchCategory.all &&
        response != null &&
        response.hasResults;
    final allPage = response?.allPage ?? state.page;
    final canNext =
        hasResults && state.page < (allPage > 0 ? allPage : state.page + 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !TickerMode.valuesOf(context).enabled ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final next = SearchToolbarState(
        visible:
            state.category == SearchCategory.all &&
            (hasResults || state.page > 1),
        page: state.page,
        loading: state.loading,
        canPrev: state.page > 1,
        canNext: canNext,
        onPrev: () => _runSearch(
          page: state.page - 1,
          scrollToTopOnSuccess: true,
          recordHistory: false,
        ),
        onNext: () => _runSearch(
          page: state.page + 1,
          scrollToTopOnSuccess: true,
          recordHistory: false,
        ),
        onCloseSearch: state.isSearchActive ? _returnToDiscovery : null,
      );
      // Always refresh the callbacks as well as the visible paging values.
      // They close over the current SearchState page; keeping an older state
      // object here makes the FAB look correct while invoking a stale page.
      ref.read(searchToolbarStateProvider.notifier).state = next;
    });
  }

  void _dismissTransientRoutes() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst);
  }

  void _releaseSearchFocus() {
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  void _handleSearchStateChanged(SearchState? previous, SearchState next) {
    if (!mounted) return;
    if (previous != null) {
      final queryChanged =
          previous.category != next.category ||
          previous.source != next.source ||
          previous.keyword != next.keyword;
      // A page append must never reset the scroll position. It is in flight
      // while loadingMore is true, and completes with an incremented
      // appendCount. Guessing from page/response treated a merged response as
      // a fresh search and jumped the user back to the top.
      final appendInProgress =
          next.loadingMore ||
          next.appendCount > previous.appendCount ||
          previous.loadingMore;
      if (queryChanged || !appendInProgress && previous.page != next.page) {
        _resetResultsScroll();
      }
    }
    if (next.error != null && next.error != previous?.error) {
      _dismissSearchErrorToast();
      _searchErrorToast = showAppToast(
        context,
        next.error!,
        type: AppToastType.error,
      );
    } else if (next.error == null && previous?.error != null) {
      _dismissSearchErrorToast();
    }
  }

  void _resetResultsScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_resultsScrollController.hasClients) return;
      _resultsScrollController.jumpTo(
        _resultsScrollController.position.minScrollExtent,
      );
    });
  }

  void _dismissSearchErrorToast() {
    final toast = _searchErrorToast;
    _searchErrorToast = null;
    dismissAppToast(toast, showRemoveAnimation: false);
  }

  MusicSource _sourceForSearchRequest(SearchState state) {
    final enabled = ref.read(effectiveSearchSourcesProvider);
    return state.source == MusicSource.all || !enabled.contains(state.source)
        ? MusicSource.all
        : state.source;
  }
}
