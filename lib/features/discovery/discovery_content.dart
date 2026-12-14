import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/music_api.dart';
import '../../core/models/enums.dart';
import '../../core/models/playlist_summary.dart';
import '../../core/ui/app_refresh_indicator.dart';
import '../../core/ui/car_display_layout.dart';
import '../../theme/app_motion.dart';
import '../shell/shell_bottom_area.dart';
import 'discovery_browse_cache.dart';
import 'discovery_controller.dart';
import 'widgets/discovery_helpers.dart';
import 'widgets/discovery_placeholders.dart';
import 'widgets/discovery_source_selector.dart';
import 'widgets/leaderboard_spotlight.dart';
import 'widgets/masonry_playlist_grid.dart';

class DiscoveryContent extends ConsumerStatefulWidget {
  const DiscoveryContent({super.key});

  @override
  ConsumerState<DiscoveryContent> createState() => _DiscoveryContentState();
}

class _DiscoveryContentState extends ConsumerState<DiscoveryContent> {
  late final PageController _pageController;
  int _page = 0;

  // True while a programmatic animateToPage (e.g. a capsule tap) is running,
  // so the intermediate pages it scrolls past don't feed back into the
  // selected-source provider and make the capsule indicator flicker.
  bool _syncingFromController = false;

  @override
  void initState() {
    super.initState();
    final sources = ref.read(discoverySourcesProvider);
    final selected = ref.read(selectedDiscoverySourceProvider);
    _page = math.max(0, sources.indexOf(selected));
    _pageController = PageController(initialPage: _page);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  // Swiping the pager selects the platform it lands on. Updates that come from
  // a programmatic move are ignored here (see _syncingFromController).
  void _handlePageChanged(int index, List<MusicSource> sources) {
    if (_syncingFromController || index < 0 || index >= sources.length) return;
    _page = index;
    ref.read(selectedDiscoverySourceProvider.notifier).state = sources[index];
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(discoverySourcesProvider);

    // External switch (capsule tap): animate the pager to that platform. A
    // swipe-driven change already set _page to the target, so it is skipped
    // here and never fights the in-progress drag.
    ref.listen<MusicSource>(selectedDiscoverySourceProvider, (previous, next) {
      if (next == previous) return;
      final index = sources.indexOf(next);
      if (index < 0 || index == _page || !_pageController.hasClients) return;
      _page = index;
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController.jumpToPage(index);
        return;
      }
      _syncingFromController = true;
      _pageController
          .animateToPage(
            index,
            duration: AppMotion.medium,
            curve: AppMotion.emphasized,
          )
          .whenComplete(() => _syncingFromController = false);
    });

    return Column(
      children: [
        DiscoverySourceSelector(sources: sources),
        const SizedBox(height: 6),
        Expanded(
          // Real, finger-following horizontal paging like the original 1.0.8
          // and like the player's three-page loop — you can see the next
          // platform slide in while dragging. Vertical scrolling still wins
          // because it is a different axis; the leaderboard's inner horizontal
          // list stays the innermost scrollable, so it keeps its own swipes.
          child: PageView.builder(
            key: const ValueKey('discovery-source-pager'),
            controller: _pageController,
            // Default PageScrollPhysics (Clamping on Android): snaps cleanly
            // with no edge rubber-band, so a fast diagonal swipe no longer
            // has a bouncing overscroll stealing the vertical gesture.
            itemCount: sources.length,
            onPageChanged: (index) => _handlePageChanged(index, sources),
            itemBuilder: (context, index) => RepaintBoundary(
              key: ValueKey('discovery-page-${sources[index].code}'),
              child: _DiscoverySourcePage(
                key: ValueKey(sources[index]),
                source: sources[index],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DiscoverySourcePage extends ConsumerWidget {
  const _DiscoverySourcePage({super.key, required this.source});

  final MusicSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoryId = ref.watch(selectedDiscoveryCategoryProvider(source));
    // 分类切换只更新精选歌单，排行榜所在的页面骨架保持挂载。
    return _DiscoveryList(
      source: source,
      categoryId: categoryId,
      browseCache: ref.watch(discoveryBrowseCacheProvider),
      featured: ref.watch(featuredPlaylistsProvider(source)),
      onRefresh: () async {
        ref.invalidate(featuredPlaylistsProvider(source));
        ref.invalidate(leaderboardBoardsProvider(source));
        await Future.wait([
          ref.read(featuredPlaylistsProvider(source).future),
          ref.read(leaderboardBoardsProvider(source).future),
        ]);
      },
      onRetry: () => ref.invalidate(featuredPlaylistsProvider(source)),
      onLoadMore: (page) => ref
          .read(musicApiProvider)
          .featuredPlaylists(
            source: source,
            page: page,
            limit: discoveryPlaylistPageSize,
            categoryId: categoryId,
          ),
    );
  }
}

class _DiscoveryList extends StatefulWidget {
  const _DiscoveryList({
    required this.source,
    required this.categoryId,
    required this.browseCache,
    required this.featured,
    required this.onRefresh,
    required this.onRetry,
    required this.onLoadMore,
  });

  final MusicSource source;
  final String categoryId;
  final DiscoveryBrowseCache browseCache;

  /// 当前分类的首页数据；loading / error 只影响歌单区块。
  final AsyncValue<List<PlaylistSummary>> featured;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final Future<List<PlaylistSummary>> Function(int page) onLoadMore;

  @override
  State<_DiscoveryList> createState() => _DiscoveryListState();
}

class _DiscoveryListState extends State<_DiscoveryList> {
  late final ScrollController _scrollController;
  late List<PlaylistSummary> _items;
  double _scrollOffset = 0;
  int _requestGeneration = 0;
  bool _scrollResetPending = false;
  var _nextPage = 2;
  var _loadingMore = false;
  var _hasMore = true;
  Object? _loadMoreError;

  /// 只认已到达的数据；分类切换期间 provider 处于 loading，此时不分页。
  List<PlaylistSummary>? get _loadedItems =>
      widget.featured.isLoading ? null : widget.featured.asData?.value;

  @override
  void initState() {
    super.initState();
    _reset(_loadedItems);
    final saved = widget.browseCache.restore(
      source: widget.source,
      categoryId: widget.categoryId,
      firstPage: _loadedItems,
    );
    if (saved != null) {
      _items = saved.items;
      _nextPage = saved.nextPage;
      _hasMore = saved.hasMore;
      _scrollOffset = saved.scrollOffset;
    }
    // The offset belongs to the cached list. PageStorage must not restore an
    // old deep offset after that list was refreshed or evicted.
    _scrollController = ScrollController(
      initialScrollOffset: _scrollOffset,
      keepScrollOffset: false,
    )..addListener(_onScroll);
    _scheduleFillViewport();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) _scheduleFillViewport();
  }

  @override
  void didUpdateWidget(covariant _DiscoveryList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldItems = oldWidget.featured.isLoading
        ? null
        : oldWidget.featured.asData?.value;
    if (oldWidget.source != widget.source ||
        oldWidget.categoryId != widget.categoryId ||
        !identical(oldItems, _loadedItems)) {
      _reset(_loadedItems);
      _scrollResetPending = true;
      final generation = _requestGeneration;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _requestGeneration) return;
        _scrollResetPending = false;
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
        _maybeLoadMore();
      });
      _scheduleFillViewport();
    }
  }

  @override
  void dispose() {
    _requestGeneration++;
    widget.browseCache.save(
      source: widget.source,
      categoryId: widget.categoryId,
      firstPage: _loadedItems,
      items: _items,
      nextPage: _nextPage,
      hasMore: _hasMore,
      scrollOffset: _scrollOffset,
    );
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _reset(List<PlaylistSummary>? items) {
    _requestGeneration++;
    _scrollOffset = 0;
    _items = List<PlaylistSummary>.from(items ?? const <PlaylistSummary>[]);
    _nextPage = 2;
    _loadingMore = false;
    _hasMore = items != null && items.isNotEmpty;
    _loadMoreError = null;
  }

  void _scheduleFillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLoadMore());
  }

  void _onScroll() {
    if (!_scrollResetPending && _scrollController.hasClients) {
      _scrollOffset = _scrollController.offset;
    }
    _maybeLoadMore();
  }

  void _maybeLoadMore() {
    if (!mounted ||
        _scrollResetPending ||
        !TickerMode.valuesOf(context).enabled ||
        !_scrollController.hasClients ||
        _scrollController.position.extentAfter > 600) {
      return;
    }
    _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loadedItems == null) return;
    final generation = _requestGeneration;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await widget.onLoadMore(_nextPage);
      if (!mounted || generation != _requestGeneration) return;
      final seen = _items.map((item) => item.key).toSet();
      final additions = [
        for (final item in page)
          if (seen.add(item.key)) item,
      ];
      setState(() {
        _items = [..._items, ...additions];
        _nextPage++;
        _hasMore = page.isNotEmpty && additions.isNotEmpty;
      });
      if (_hasMore) _scheduleFillViewport();
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadMoreError = error);
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  /// 「精选歌单」区块：加载 / 错误 / 空 / 网格。只有这一块随分类切换变化。
  /// 网格是懒加载的 sliver；加载、错误、空态放在常驻的切换器里淡入淡出。
  List<Widget> _buildFeaturedSlivers(double maxWidth) {
    final loaded = _loadedItems;
    Widget status;
    Key key;
    if (loaded == null) {
      key = ValueKey(
        widget.featured.hasError ? 'featured-error' : 'featured-loading',
      );
      status = widget.featured.hasError && !widget.featured.isLoading
          ? DiscoverySectionError(
              message: discoveryFriendlyError(widget.featured.error!),
              onRetry: widget.onRetry,
            )
          : const DiscoverySectionLoading();
    } else if (_items.isEmpty) {
      key = const ValueKey('featured-empty');
      status = const DiscoverySectionEmpty();
    } else {
      key = ValueKey('featured-grid-${widget.categoryId}');
      status = const SizedBox.shrink();
    }
    return [
      SliverToBoxAdapter(
        key: const ValueKey('featured-status'),
        child: AnimatedSwitcher(
          duration: AppMotion.medium,
          switchInCurve: AppMotion.emphasizedDecelerate,
          switchOutCurve: AppMotion.emphasizedAccelerate,
          // 只按当前内容占位：淡出的旧状态叠在网格上，不把卡片往下推。
          layoutBuilder: (current, previous) => Stack(
            clipBehavior: Clip.none,
            children: [
              for (final child in previous)
                Positioned(top: 0, left: 0, right: 0, child: child),
              ?current,
            ],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: animation.drive(
                Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero),
              ),
              child: child,
            ),
          ),
          child: KeyedSubtree(key: key, child: status),
        ),
      ),
      if (loaded != null && _items.isNotEmpty) ...[
        SliverMasonryPlaylistGrid(
          key: ValueKey('featured-grid-${widget.categoryId}'),
          items: _items,
          animateInitialItems: false,
          maxWidth: maxWidth,
        ),
        if (_loadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: 18),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (_loadMoreError != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Center(
                child: IconButton.filledTonal(
                  tooltip: '重新加载',
                  onPressed: _loadMore,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            ),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final constraints = CarDisplayLayout.contentConstraints(
      context,
      maxWidth: 960,
    );
    return AppRefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        key: PageStorageKey('discovery-${widget.source.code}-scroll'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              12,
              2,
              12,
              ShellBottomArea.contentPadding(context, 156),
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: constraints,
                      child: RepaintBoundary(
                        child: LeaderboardSpotlight(source: widget.source),
                      ),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 20)),
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: constraints,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                          child: Text(
                            '精选歌单',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                ..._buildFeaturedSlivers(constraints.maxWidth),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
