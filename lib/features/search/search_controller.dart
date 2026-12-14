import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/dio_factory.dart';
import '../../core/api/music_api.dart';
import '../../core/models/apple_music_service.dart';
import '../../core/models/catalog_result.dart';
import '../../core/models/enums.dart';
import '../../core/models/music_info.dart';
import '../../core/models/search_response.dart';
import '../../core/models/search_category.dart';
import '../../core/services/app_logger.dart';
import '../../core/storage/apple_music_card_store.dart';
import '../../core/storage/settings_store.dart';

class SearchQuery {
  const SearchQuery({
    required this.keyword,
    required this.source,
    required this.page,
    this.category = SearchCategory.songs,
  });

  final String keyword;
  final MusicSource source;
  final int page;
  final SearchCategory category;

  SearchQuery copyWith({
    String? keyword,
    MusicSource? source,
    int? page,
    SearchCategory? category,
  }) => SearchQuery(
    keyword: keyword ?? this.keyword,
    source: source ?? this.source,
    page: page ?? this.page,
    category: category ?? this.category,
  );

  @override
  bool operator ==(Object other) =>
      other is SearchQuery &&
      other.keyword == keyword &&
      other.source == source &&
      other.page == page &&
      other.category == category;

  @override
  int get hashCode => Object.hash(keyword, source, page, category);
}

class SearchState {
  const SearchState({
    this.keyword = '',
    this.category = SearchCategory.songs,
    this.source = MusicSource.all,
    this.page = 1,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.loadMoreError,
    this.response,
    this.searchActive = false,
    this.appendCount = 0,
  });

  final String keyword;
  final SearchCategory category;
  final MusicSource source;
  final int page;
  final bool loading;
  final bool loadingMore;
  final String? error;
  final String? loadMoreError;
  final SearchResponse? response;
  final bool searchActive;

  /// Increments every time a page is appended. The UI uses this to tell an
  /// append apart from a fresh search without guessing from page/response.
  final int appendCount;

  bool get hasMore {
    final current = response;
    return current != null && page < current.allPage;
  }

  bool get isSearchActive =>
      searchActive || loading || response != null || keyword.trim().isNotEmpty;

  SearchState copyWith({
    SearchCategory? category,
    String? keyword,
    MusicSource? source,
    int? page,
    bool? loading,
    bool? loadingMore,
    Object? error = _sentinel,
    Object? loadMoreError = _sentinel,
    Object? response = _sentinel,
    bool? searchActive,
    int? appendCount,
  }) => SearchState(
    category: category ?? this.category,
    keyword: keyword ?? this.keyword,
    source: source ?? this.source,
    page: page ?? this.page,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    error: identical(error, _sentinel) ? this.error : error as String?,
    loadMoreError: identical(loadMoreError, _sentinel)
        ? this.loadMoreError
        : loadMoreError as String?,
    response: identical(response, _sentinel)
        ? this.response
        : response as SearchResponse?,
    searchActive: searchActive ?? this.searchActive,
    appendCount: appendCount ?? this.appendCount,
  );

  static const _sentinel = Object();
}

class SearchController extends Notifier<SearchState> {
  Object? _activeRequest;
  final Map<SearchQuery, SearchResponse> _responseCache =
      <SearchQuery, SearchResponse>{};
  int _settingsRevision = 0;
  final Map<SearchCategory, int> _categoryPages = {};
  final Map<SearchQuery, Future<SearchResponse>> _inFlight =
      <SearchQuery, Future<SearchResponse>>{};

  @override
  SearchState build() {
    ref.onDispose(() {
      _activeRequest = null;
      _settingsRevision++;
      _responseCache.clear();
      _inFlight.clear();
    });
    ref.listen<Set<MusicSource>>(effectiveSearchSourcesProvider, (
      previous,
      next,
    ) {
      _activeRequest = Object();
      _settingsRevision++;
      _categoryPages.clear();
      _inFlight.clear();
      _responseCache.removeWhere(
        (query, _) =>
            query.source == MusicSource.all ||
            query.source == MusicSource.am ||
            (query.source != MusicSource.all && !next.contains(query.source)),
      );
      final activeSource = state.isSearchActive
          ? _sourceEnabled(state.source, next)
                ? state.source
                : _defaultSearchSource(next)
          : _defaultSearchSource(next);
      final keyword = state.keyword;
      state = state.copyWith(
        source: activeSource,
        page: 1,
        loading: false,
        error: null,
        response: null,
      );
      if (keyword.trim().isNotEmpty) {
        unawaited(search(keyword: keyword, source: activeSource));
      }
    });
    ref.listen<MusicSource>(
      settingsProvider.select((settings) => settings.defaultSearchSource),
      (previous, next) {
        if (state.isSearchActive) return;
        final source = _defaultSearchSource();
        if (state.source == source) return;
        state = state.copyWith(source: source);
      },
    );
    ref.listen<List<MusicSource>>(
      settingsProvider.select((settings) => settings.discoverySourceOrder),
      (previous, next) {
        if (state.source == MusicSource.all) _activeRequest = Object();
        _settingsRevision++;
        _categoryPages.clear();
        _inFlight.clear();
        _responseCache.removeWhere(
          (query, _) => query.source == MusicSource.all,
        );
        if (state.isSearchActive &&
            state.source == MusicSource.all &&
            state.keyword.trim().isNotEmpty) {
          unawaited(search(keyword: state.keyword, source: MusicSource.all));
        }
      },
    );
    ref.listen<AsyncValue<AppleMusicService>>(appleMusicServiceProvider, (
      previous,
      next,
    ) {
      final service = next.asData?.value;
      final priorService = previous?.valueOrNull;
      if (service == null || priorService == null || priorService == service) {
        return;
      }
      bool usesApple(MusicSource source) =>
          source == MusicSource.am || source == MusicSource.all;
      _settingsRevision++;
      _responseCache.removeWhere((query, _) => usesApple(query.source));
      _inFlight.removeWhere((query, _) => usesApple(query.source));
      if (!usesApple(state.source) || !state.isSearchActive) return;
      _activeRequest = Object();
      _categoryPages.clear();
      state = state.copyWith(
        page: 1,
        loading: false,
        error: null,
        response: null,
      );
      if (state.keyword.trim().isNotEmpty) {
        unawaited(search(keyword: state.keyword, source: state.source));
      }
    });
    return SearchState(source: _defaultSearchSource());
  }

  void setSource(MusicSource source) {
    final enabled = ref.read(effectiveSearchSourcesProvider);
    if (source != MusicSource.all && !enabled.contains(source)) return;
    if (source == state.source) return;
    _categoryPages.clear();
    state = state.copyWith(source: source);
    if (state.keyword.trim().isNotEmpty) {
      search(keyword: state.keyword, source: source, page: 1);
    }
  }

  void setCategory(SearchCategory category) {
    if (category == state.category) return;
    _categoryPages[state.category] = state.page;
    final page = _categoryPages[category] ?? 1;
    state = state.copyWith(
      category: category,
      page: page,
      response: null,
      error: null,
    );
    if (state.keyword.isNotEmpty) {
      unawaited(search(keyword: state.keyword, page: page));
    }
  }

  Future<void> search({
    required String keyword,
    MusicSource? source,
    int page = 1,
    bool append = false,
  }) async {
    final cleaned = keyword.trim();
    if (cleaned.isEmpty) {
      state = state.copyWith(error: '请输入歌名、歌手或专辑');
      return;
    }

    final activeSource = source ?? state.source;
    if (cleaned != state.keyword || activeSource != state.source) {
      _categoryPages.clear();
    }
    final revision = _settingsRevision;
    final query = SearchQuery(
      keyword: cleaned,
      source: activeSource,
      page: page,
      category: state.category,
    );

    // Identity-only marker: the underlying SDK fan-out doesn't accept a
    // CancelToken, so we just stamp each call with a fresh Object() and
    // discard the result if a newer call has started since.
    final request = Object();
    _activeRequest = request;

    state = state.copyWith(
      keyword: cleaned,
      source: activeSource,
      page: page,
      loading: !append,
      loadingMore: append,
      error: null,
      loadMoreError: null,
      searchActive: true,
      response: append ? state.response : null,
    );

    final cached = _responseCache[query];
    if (cached != null) {
      state = state.copyWith(
        response: append ? _mergePages(state.response, cached) : cached,
        loading: false,
        loadingMore: false,
        appendCount: append ? state.appendCount + 1 : state.appendCount,
      );
      return;
    }

    // NOTE: do NOT force `loading` back to true here. A load-more (append)
    // already set loading:false / loadingMore:true above; flipping loading
    // to true made CatalogResults swap the whole list for the full-screen
    // "正在搜索" view, which detached the ScrollController and jumped to top.
    // A fresh search already has loading:true from the copyWith above.
    final existing = _inFlight[query];
    final future =
        existing ??
        Future<SearchResponse>.sync(
          () => ref
              .read(musicApiProvider)
              .searchContent(
                keyword: cleaned,
                source: activeSource,
                category: query.category,
                page: page,
              ),
        );
    if (existing == null) {
      _inFlight[query] = future;
    }
    unawaited(
      AppLogger.write(
        'search',
        '${existing == null ? 'START' : 'JOIN'} keyword="$cleaned" '
            'source=${activeSource.code} page=$page '
            'adapter=${currentNetworkAdapterLabel()}',
      ),
    );
    try {
      final result = await future;
      // Catalog failures are returned as notices, not thrown. Keep them
      // retryable when a user switches categories or submits the query again.
      if (revision == _settingsRevision && result.notices.isEmpty) {
        if (_responseCache.length >= 48) {
          _responseCache.remove(_responseCache.keys.first);
        }
        _responseCache[query] = result;
      }
      if (!identical(request, _activeRequest)) return;
      unawaited(
        AppLogger.write(
          'search',
          'OK keyword="$cleaned" source=${activeSource.code} '
              'page=$page count=${result.list.length}',
        ),
      );
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        response: append ? _mergePages(state.response, result) : result,
        appendCount: append ? state.appendCount + 1 : state.appendCount,
        error: null,
      );
    } on DioException catch (e) {
      if (!identical(request, _activeRequest)) return;
      unawaited(
        AppLogger.write(
          'search',
          'FAIL keyword="$cleaned" source=${activeSource.code} '
              'page=$page error=$e',
        ),
      );
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: append ? null : describeDioError(e),
        loadMoreError: append ? describeDioError(e) : null,
      );
    } catch (e) {
      if (!identical(request, _activeRequest)) return;
      unawaited(
        AppLogger.write(
          'search',
          'FAIL keyword="$cleaned" source=${activeSource.code} '
              'page=$page error=$e',
        ),
      );
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: append ? null : e.toString(),
        loadMoreError: append ? e.toString() : null,
      );
    } finally {
      if (existing == null && identical(_inFlight[query], future)) {
        _inFlight.remove(query);
      }
    }
  }

  Future<void> loadMore() {
    if (state.category == SearchCategory.all ||
        state.loading ||
        state.loadingMore ||
        !state.hasMore) {
      return Future<void>.value();
    }
    return search(keyword: state.keyword, page: state.page + 1, append: true);
  }

  SearchResponse _mergePages(SearchResponse? previous, SearchResponse next) {
    if (previous == null) return next;

    // Songs live in `list`; albums/artists/playlists live in `catalog`. Merge
    // whichever collection the current category actually uses, de-duplicated.
    final seenMusic = <String>{};
    final mergedList = <MusicInfo>[
      for (final music in [...previous.list, ...next.list])
        if (seenMusic.add('${music.source.code}:${music.id}')) music,
    ];

    final mergedCatalog = <SearchCategory, List<CatalogItem>>{
      ...previous.catalog,
    };
    for (final entry in next.catalog.entries) {
      final seenItem = <String>{};
      final combined = <CatalogItem>[
        for (final item in [
          ...mergedCatalog[entry.key] ?? const <CatalogItem>[],
          ...entry.value,
        ])
          if (seenItem.add(item.key)) item,
      ];
      mergedCatalog[entry.key] = combined;
    }

    final category = state.category;
    final mergedCount = category == SearchCategory.songs
        ? mergedList.length
        : mergedCatalog[category]?.length ?? 0;
    return SearchResponse(
      list: mergedList,
      page: next.page,
      limit: next.limit,
      allPage: next.allPage,
      total: next.total > 0 ? next.total : mergedCount,
      source: next.source,
      catalog: mergedCatalog,
      notices: {...previous.notices, ...next.notices}.toList(growable: false),
    );
  }

  void retry() {
    if (state.loadMoreError != null) {
      unawaited(loadMore());
      return;
    }
    _responseCache.remove(
      SearchQuery(
        keyword: state.keyword,
        source: state.source,
        page: state.page,
        category: state.category,
      ),
    );
    unawaited(search(keyword: state.keyword, page: state.page));
  }

  void clearError() {
    if (state.error != null) state = state.copyWith(error: null);
  }

  void resetToDiscovery() {
    _categoryPages.clear();
    _activeRequest = Object();
    state = SearchState(source: _defaultSearchSource());
  }

  bool _sourceEnabled(MusicSource source, Set<MusicSource> enabled) =>
      source == MusicSource.all || enabled.contains(source);

  MusicSource _defaultSearchSource([Set<MusicSource>? enabledSources]) {
    final settings = ref.read(settingsProvider);
    final enabled =
        enabledSources ??
        ref.read<Set<MusicSource>>(effectiveSearchSourcesProvider);
    return settings.effectiveDefaultSearchSource(enabled);
  }
}

final searchControllerProvider =
    NotifierProvider<SearchController, SearchState>(SearchController.new);
