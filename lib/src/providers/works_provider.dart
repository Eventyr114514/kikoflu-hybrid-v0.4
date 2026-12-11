import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:equatable/equatable.dart';

import '../models/work.dart';
import '../services/kikoeru_api_service.dart' hide kikoeruApiServiceProvider;
import '../services/diag_log.dart';
import '../services/log_service.dart';
import 'auth_provider.dart';
import 'local_source_provider.dart';
import 'settings_provider.dart';
import '../models/sort_options.dart';
import 'subtitle_library_provider.dart';
import '../utils/subtitle_filter.dart';
import '../utils/paged_collection.dart';
import '../utils/persistent_enum_preference.dart';

final _log = LogService.instance;

// Display mode - 展示模式
enum DisplayMode {
  all('all', '全部作品'),
  popular('popular', '热门推荐'),
  recommended('recommended', '推荐');

  const DisplayMode(this.value, this.label);
  final String value;
  final String label;
}

// Layout types - 参考原始代码的三种布局
enum LayoutType {
  list, // 列表布局
  smallGrid, // 小网格布局 (3列)
  bigGrid // 大网格布局 (2列)
}

class WorksModeSnapshot extends Equatable {
  static const _noValue = Object();

  final List<Work> works;
  final List<Work> rawWorks;
  final bool isLoading;
  final bool isRefreshing;
  final bool isLoadingMore;
  final String? error;
  final String? loadMoreError;
  final int currentPage;
  final int totalCount;
  final bool hasMore;
  final bool isLastPage;

  /// 本次列表是否处于「one 站不可达，仅本地库」模式
  final bool offlineFromRemote;

  const WorksModeSnapshot({
    this.works = const [],
    this.rawWorks = const [],
    this.isLoading = false,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
    this.currentPage = 1,
    this.totalCount = 0,
    this.hasMore = true,
    this.isLastPage = false,
    this.offlineFromRemote = false,
  });

  WorksModeSnapshot copyWith({
    List<Work>? works,
    List<Work>? rawWorks,
    bool? isLoading,
    bool? isRefreshing,
    bool? isLoadingMore,
    Object? error = _noValue,
    Object? loadMoreError = _noValue,
    int? currentPage,
    int? totalCount,
    bool? hasMore,
    bool? isLastPage,
    bool? offlineFromRemote,
  }) {
    return WorksModeSnapshot(
      works: works ?? this.works,
      rawWorks: rawWorks ?? this.rawWorks,
      isLoading: isLoading ?? this.isLoading,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error == _noValue ? this.error : error as String?,
      loadMoreError: loadMoreError == _noValue
          ? this.loadMoreError
          : loadMoreError as String?,
      currentPage: currentPage ?? this.currentPage,
      totalCount: totalCount ?? this.totalCount,
      hasMore: hasMore ?? this.hasMore,
      isLastPage: isLastPage ?? this.isLastPage,
      offlineFromRemote: offlineFromRemote ?? this.offlineFromRemote,
    );
  }

  @override
  List<Object?> get props => [
        works,
        rawWorks,
        isLoading,
        isRefreshing,
        isLoadingMore,
        error,
        loadMoreError,
        currentPage,
        totalCount,
        hasMore,
        isLastPage,
        offlineFromRemote,
      ];
}

// Works state
class WorksState extends Equatable {
  final LayoutType layoutType;
  final SortOrder sortOption;
  final SortDirection sortDirection;
  final DisplayMode displayMode;
  final int subtitleFilter; // 0: 全部, 1: 有字幕
  final int basePageSize; // 用户设置的基础分页大小
  final Map<DisplayMode, WorksModeSnapshot> modeStates;

  // 实际使用的分页大小（字幕筛选时翻倍）
  int get pageSize => SubtitleFilterMode.fromValue(subtitleFilter).isActive
      ? basePageSize * 2
      : basePageSize;

  WorksState({
    this.layoutType = LayoutType.bigGrid, // 默认大网格布局
    this.sortOption = SortOrder.release,
    this.sortDirection = SortDirection.desc,
    this.displayMode = DisplayMode.all, // 默认显示全部作品
    this.subtitleFilter = 0, // 默认显示全部
    this.basePageSize = 40, // 全部模式每页40条
    Map<DisplayMode, WorksModeSnapshot>? modeStates,
  }) : modeStates = modeStates ?? _createInitialModeStates();

  WorksState copyWith({
    LayoutType? layoutType,
    SortOrder? sortOption,
    SortDirection? sortDirection,
    DisplayMode? displayMode,
    int? subtitleFilter,
    int? basePageSize,
    Map<DisplayMode, WorksModeSnapshot>? modeStates,
  }) {
    return WorksState(
      layoutType: layoutType ?? this.layoutType,
      sortOption: sortOption ?? this.sortOption,
      sortDirection: sortDirection ?? this.sortDirection,
      displayMode: displayMode ?? this.displayMode,
      subtitleFilter: subtitleFilter ?? this.subtitleFilter,
      basePageSize: basePageSize ?? this.basePageSize,
      modeStates: modeStates ?? this.modeStates,
    );
  }

  WorksModeSnapshot get _currentModeState =>
      modeStates[displayMode] ?? const WorksModeSnapshot();

  List<Work> get works => _currentModeState.works;
  List<Work> get rawWorks => _currentModeState.rawWorks;
  bool get isLoading => _currentModeState.isLoading;
  bool get isRefreshing => _currentModeState.isRefreshing;
  bool get isLoadingMore => _currentModeState.isLoadingMore;
  String? get error => _currentModeState.error;
  String? get loadMoreError => _currentModeState.loadMoreError;
  int get currentPage => _currentModeState.currentPage;
  int get totalCount => _currentModeState.totalCount;
  bool get hasMore => _currentModeState.hasMore;
  bool get isLastPage => _currentModeState.isLastPage;
  bool get offlineFromRemote => _currentModeState.offlineFromRemote;

  static Map<DisplayMode, WorksModeSnapshot> _createInitialModeStates() {
    return {
      for (final mode in DisplayMode.values) mode: const WorksModeSnapshot(),
    };
  }

  @override
  List<Object?> get props => [
        layoutType,
        sortOption,
        sortDirection,
        displayMode,
        subtitleFilter,
        basePageSize,
        modeStates,
      ];
}

// Works notifier
class WorksNotifier extends StateNotifier<WorksState> {
  static const String layoutPreferenceKey = 'works_layout_type';

  final KikoeruApiService _apiService;
  final Ref _ref;
  final _layoutPreference = PersistentEnumPreference<LayoutType>(
    key: layoutPreferenceKey,
    values: LayoutType.values,
    fallback: LayoutType.bigGrid,
  );
  final Map<DisplayMode, PagedRequestGate> _requestGates = {
    for (final mode in DisplayMode.values) mode: PagedRequestGate(),
  };

  WorksNotifier(
    this._apiService,
    this._ref, {
    int initialPageSize = 40,
    SortOrder initialSortOption = SortOrder.release,
    SortDirection initialSortDirection = SortDirection.desc,
  }) : super(WorksState(
          basePageSize: initialPageSize,
          sortOption: initialSortOption,
          sortDirection: initialSortDirection,
        )) {
    _loadLayoutPreference();
  }

  Future<void> _loadLayoutPreference() async {
    final layoutType = await _layoutPreference.load();
    if (!mounted || layoutType == null || layoutType == state.layoutType) {
      return;
    }
    state = state.copyWith(layoutType: layoutType);
  }

  WorksModeSnapshot _getModeState(DisplayMode mode) {
    return state.modeStates[mode] ?? const WorksModeSnapshot();
  }

  void _updateModeState(
    DisplayMode mode,
    WorksModeSnapshot Function(WorksModeSnapshot current) updater,
  ) {
    final updatedStates =
        Map<DisplayMode, WorksModeSnapshot>.from(state.modeStates);
    final currentSnapshot = _getModeState(mode);
    updatedStates[mode] = updater(currentSnapshot);
    state = state.copyWith(modeStates: updatedStates);
  }

  void _updateActiveModeState(
    WorksModeSnapshot Function(WorksModeSnapshot current) updater,
  ) {
    _updateModeState(state.displayMode, updater);
  }

  void updatePageSize(int newSize) {
    if (state.basePageSize == newSize) return;
    state = state.copyWith(basePageSize: newSize);
    loadWorks(targetPage: 1, supersede: true);
  }

  Future<void> loadWorks({
    bool refresh = false,
    int? targetPage,
    bool append = false,
    bool supersede = false,
  }) async {
    final mode = state.displayMode;
    final modeState = _getModeState(mode);
    final requestGate = _requestGates[mode]!;
    final requestToken = requestGate.begin(supersede: supersede);

    if (requestToken == null) {
      _log.captureOutput('[WorksProvider] Already loading, skipping');
      return;
    }

    final previousPage = modeState.currentPage;
    final isAllMode = mode == DisplayMode.all;
    final page = targetPage ??
        (isAllMode ? previousPage : (refresh ? 1 : previousPage + 1));
    final shouldAppend = !isAllMode && page > 1;

    _log.captureOutput(
        '[WorksProvider] Loading works - mode: $mode, page: $page, refresh: $refresh, currentPage: $previousPage, targetPage: $targetPage');

    _updateModeState(
      mode,
      (snapshot) => snapshot.copyWith(
        isLoading: true,
        isRefreshing: !append,
        isLoadingMore: append,
        error: null,
        loadMoreError: null,
      ),
    );

    try {
      final pageSize = state.pageSize;
      final sortOption = state.sortOption;
      final sortDirection = state.sortDirection;

      // 当字幕筛选开启时，不发送 subtitle 参数给服务器，而是在前端过滤
      // 这样可以同时显示服务器有字幕 和 本地字幕库有字幕的作品
      const serverSubtitleParam = 0; // 始终请求所有作品，前端过滤

      // ---- 第一源：one 站；第二源：本地 Kikoeru ----
      // 两路并发：one 站被墙/代理没起时会一直等到超时，若串行，本地库的好内容
      // 也要跟着干等。并发之后谁先回来都不影响最终合并结果。
      String? remoteError;
      final forceLocalOnly = await _ref
          .read(forceLocalOnlyProvider.notifier)
          .isEnabledForLoad();

      final localSource = _ref.read(localSourceProvider);

      Future<Map<String, dynamic>?> fetchRemote() async {
        // 用户手动切到「仅本地」：这不是错误，安静跳过即可。
        if (forceLocalOnly) return null;
        if (mode == DisplayMode.popular) {
          return _apiService.getPopularWorks(
            page: page,
            pageSize: pageSize,
            subtitle: serverSubtitleParam,
          );
        }
        if (mode == DisplayMode.recommended) {
          final currentUser = _ref.read(authProvider).currentUser;
          final recommenderUuid = currentUser?.recommenderUuid ??
              '766cc58d-7f1e-4958-9a93-913400f378dc';
          return _apiService.getRecommendedWorks(
            recommenderUuid: recommenderUuid,
            page: page,
            pageSize: pageSize,
            subtitle: serverSubtitleParam,
          );
        }
        return _apiService.getWorks(
          page: page,
          order: sortOption.value,
          sort: sortOption == SortOrder.nsfw ? 'asc' : sortDirection.value,
          subtitle: serverSubtitleParam,
          pageSize: pageSize,
        );
      }

      Future<Map<String, dynamic>?> fetchLocal() {
        return localSource.fetchWorks(
          page: page,
          pageSize: pageSize,
          order: sortOption.value,
          sort: sortOption == SortOrder.nsfw ? 'asc' : sortDirection.value,
        );
      }

      final Future<Map<String, dynamic>?> remoteFuture =
          fetchRemote().catchError((Object e) {
        remoteError = e.toString();
        _log.captureOutput('[WorksProvider] one 站不可达，尝试本地库: $e');
        DiagLog.add('[works] one 站失败 p$page: $e');
        return null;
      });

      final Future<Map<String, dynamic>?> localFuture =
          fetchLocal().catchError((Object e) {
        _log.captureOutput('[WorksProvider] 本地库不可达: $e');
        DiagLog.add('[works] 本地库失败 p$page: $e');
        return null;
      });

      // one 站卡死时（域名被墙、代理没起）不能拖着本地库一起等：
      // 超过 8 秒就按「远程不可用」处理，先把本地内容铺上去。
      final results = await Future.wait([
        remoteFuture.timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            remoteError ??= 'one 站超时（8s）';
            DiagLog.add('[works] one 站超时 p$page');
            return null;
          },
        ),
        localFuture,
      ]);
      final response = results[0];
      final localResponse = results[1];

      if (!requestGate.isCurrent(requestToken)) return;

      if (response == null && localResponse == null) {
        throw Exception(
          forceLocalOnly ? '本地库不可达' : (remoteError ?? 'one 站与本地库均不可达'),
        );
      }

      final remoteWorks = (response?['works'] as List<dynamic>? ?? const [])
          .map((workJson) => Work.fromJson(workJson as Map<String, dynamic>))
          .toList();
      final localWorks = (localResponse?['works'] as List<dynamic>? ?? const [])
          .map((workJson) => Work.fromJson(workJson as Map<String, dynamic>)
              .copyWith(localSource: true))
          .toList();

      final localIds = localWorks.map((work) => work.id).toSet();
      final offline = response == null;

      List<Work> works;
      int totalCount;
      int currentPage;

      if (offline) {
        // one 站不可达：整页都用本地库
        final localPagination =
            localResponse?['pagination'] as Map<String, dynamic>?;
        works = localWorks;
        totalCount =
            localPagination?['totalCount'] as int? ?? localWorks.length;
        currentPage = localPagination?['currentPage'] as int? ?? page;
      } else {
        // 双源合并：one 站条目在前，按 id 去重；本地独有条目只补足
        // 当前页剩余名额。这样“每页 N 条”不会因为多源合并变成 N+12。
        final mergedRemote = <int, Work>{};
        for (final work in remoteWorks) {
          mergedRemote[work.id] = localIds.contains(work.id)
              ? work.copyWith(localSource: true)
              : work;
        }
        final remoteUnique = mergedRemote.values.take(pageSize).toList();
        final localOnly = <Work>[];
        for (final work in localWorks) {
          if (!mergedRemote.containsKey(work.id)) {
            localOnly.add(work);
          }
        }
        final remainingSlots = pageSize - remoteUnique.length;
        works = [
          ...remoteUnique,
          ...localOnly.take(remainingSlots > 0 ? remainingSlots : 0),
        ];
        final remotePagination =
            response['pagination'] as Map<String, dynamic>?;
        totalCount =
            remotePagination?['totalCount'] as int? ?? remoteWorks.length;
        currentPage = remotePagination?['currentPage'] as int? ?? page;
      }

      _ref.read(offlineModeProvider.notifier).state = offline;
      DiagLog.add(
        '[works] p$page 远程=${remoteWorks.length} 本地=${localWorks.length} '
        '合并=${works.length} 离线=$offline 总数=$totalCount',
      );

      final worksData = works;

      if (!requestGate.isCurrent(requestToken)) return;

      final latestModeState = _getModeState(mode);
      final newRawWorks = mergePagedItems<Work, int>(
        existing: shouldAppend ? latestModeState.rawWorks : const [],
        incoming: worksData,
        idOf: (work) => work.id,
        replace: !shouldAppend,
      );

      final blockedItems = _ref.read(blockedItemsProvider);
      final filteredWorks = _filterWorks(newRawWorks, blockedItems);

      bool hasMore;
      bool isLastPage = false;

      if (offline) {
        hasMore = (currentPage * pageSize) < totalCount;
        isLastPage = !hasMore && filteredWorks.isNotEmpty;
      } else if (mode == DisplayMode.popular || mode == DisplayMode.recommended) {
        final currentTotal = filteredWorks.length;
        hasMore = remoteWorks.length >= pageSize &&
            currentTotal < 100 &&
            currentTotal < totalCount;
        isLastPage = !hasMore && filteredWorks.isNotEmpty;
      } else {
        hasMore = (currentPage * pageSize) < totalCount;
        isLastPage = !hasMore && filteredWorks.isNotEmpty;
      }

      _log.captureOutput(
          '[WorksProvider] Loaded ${filteredWorks.length} works (remote=${remoteWorks.length}, local=${localWorks.length}, offline=$offline)');

      _updateModeState(
        mode,
        (snapshot) => snapshot.copyWith(
          works: filteredWorks,
          rawWorks: newRawWorks,
          isLoading: false,
          isRefreshing: false,
          isLoadingMore: false,
          currentPage: currentPage,
          totalCount: totalCount,
          hasMore: hasMore,
          isLastPage: isLastPage,
          offlineFromRemote: offline,
          error: null,
          loadMoreError: null,
        ),
      );
    } catch (e) {
      if (!requestGate.isCurrent(requestToken)) return;
      _log.captureOutput('Failed to load works: $e');

      final message = '加载失败: ${e.toString()}';
      _updateModeState(
        mode,
        (snapshot) => snapshot.copyWith(
          isLoading: false,
          isRefreshing: false,
          isLoadingMore: false,
          error: append ? null : message,
          loadMoreError: append ? message : null,
        ),
      );
    } finally {
      requestGate.complete(requestToken);
    }
  }

  Future<void> refresh({bool resetPage = false}) async {
    await loadWorks(
      targetPage: resetPage ? 1 : state.currentPage,
      supersede: true,
    );
  }

  Future<void> loadMore() async {
    final modeState = _getModeState(state.displayMode);
    if (modeState.isLoading || !modeState.hasMore) return;
    await loadWorks(
      targetPage: modeState.currentPage + 1,
      append: true,
    );
  }

  // 跳转到指定页(仅全部模式)
  Future<void> goToPage(int page) async {
    if (state.displayMode != DisplayMode.all) return;
    if (page < 1) return;

    // 检查页码是否超出范围
    final maxPage = (state.totalCount / state.pageSize).ceil();
    if (page > maxPage && maxPage > 0) return;

    await loadWorks(targetPage: page);
  }

  // 下一页(仅全部模式)
  Future<void> nextPage() async {
    if (state.displayMode != DisplayMode.all) return;
    if (!state.hasMore || state.isLoading) return;
    await loadWorks(targetPage: state.currentPage + 1);
  }

  // 上一页(仅全部模式)
  Future<void> previousPage() async {
    if (state.displayMode != DisplayMode.all) return;
    if (state.currentPage <= 1 || state.isLoading) return;
    await loadWorks(targetPage: state.currentPage - 1);
  }

  void setSortOption(SortOrder option) {
    if (state.sortOption != option) {
      state = state.copyWith(sortOption: option);
      refresh(resetPage: true);
    }
  }

  void setSortDirection(SortDirection direction) {
    if (state.sortDirection != direction) {
      state = state.copyWith(sortDirection: direction);
      refresh(resetPage: true);
    }
  }

  void toggleSortDirection() {
    final newDirection = state.sortDirection == SortDirection.asc
        ? SortDirection.desc
        : SortDirection.asc;
    setSortDirection(newDirection);
  }

  void setLayoutType(LayoutType layoutType) {
    if (state.layoutType == layoutType) return;
    state = state.copyWith(layoutType: layoutType);
    unawaited(_layoutPreference.save(layoutType));
  }

  void toggleLayoutType() {
    late LayoutType newLayoutType;
    switch (state.layoutType) {
      case LayoutType.bigGrid:
        newLayoutType = LayoutType.smallGrid;
        break;
      case LayoutType.smallGrid:
        newLayoutType = LayoutType.list;
        break;
      case LayoutType.list:
        newLayoutType = LayoutType.bigGrid;
        break;
    }
    setLayoutType(newLayoutType);
  }

  void clearError() {
    _updateActiveModeState((modeState) => modeState.copyWith(error: null));
  }

  // Switch between all works and popular works
  void setDisplayMode(DisplayMode mode) {
    if (state.displayMode == mode) return;

    state = state.copyWith(displayMode: mode);

    final targetState = _getModeState(mode);
    final shouldLoadInitial =
        targetState.works.isEmpty && !targetState.isLoading;

    if (shouldLoadInitial) {
      refresh(resetPage: true);
    }
  }

  bool get isSubtitleFilterActive =>
      SubtitleFilterMode.fromValue(state.subtitleFilter).isActive;

  // Cycle subtitle filter: all -> with subtitles -> all
  void toggleSubtitleFilter() {
    final currentPage = state.currentPage;
    final oldFilterMode = SubtitleFilterMode.fromValue(state.subtitleFilter);
    final newFilterMode = oldFilterMode.next;
    final newFilter = newFilterMode.value;

    int newPage;
    if (oldFilterMode == SubtitleFilterMode.all && newFilterMode.isActive) {
      newPage = ((currentPage + 1) / 2).ceil();
    } else if (oldFilterMode.isActive &&
        newFilterMode == SubtitleFilterMode.all) {
      newPage = (currentPage * 2) - 1;
    } else {
      newPage = currentPage;
    }
    newPage = newPage.clamp(1, 9999);

    state = state.copyWith(subtitleFilter: newFilter);
    loadWorks(targetPage: newPage, supersede: true);
  }

  void reapplyFilters() {
    final blockedItems = _ref.read(blockedItemsProvider);
    final updatedStates = state.modeStates.map((mode, snapshot) {
      final filteredWorks = _filterWorks(snapshot.rawWorks, blockedItems);
      return MapEntry(mode, snapshot.copyWith(works: filteredWorks));
    });
    state = state.copyWith(modeStates: updatedStates);
  }

  List<Work> _filterWorks(List<Work> works, BlockedItemsState blockedItems) {
    // 获取本地字幕库的作品ID
    final localSubtitleIds = _ref.read(subtitleLibraryProvider);
    final subtitleFilter = state.subtitleFilter;

    final subtitleFilteredWorks = filterWorksBySubtitleMode(
      works,
      localSubtitleIds,
      subtitleFilter,
    );

    return subtitleFilteredWorks.where((work) {
      // Check tags
      if (work.tags != null) {
        for (final tag in work.tags!) {
          if (blockedItems.tags.contains(tag.name)) return false;
        }
      }
      // Check CVs
      if (work.vas != null) {
        for (final va in work.vas!) {
          if (blockedItems.cvs.contains(va.name)) return false;
        }
      }
      // Check Circle
      if (work.name != null && blockedItems.circles.contains(work.name)) {
        return false;
      }
      return true;
    }).toList();
  }
}

// Provider
final worksProvider = StateNotifierProvider<WorksNotifier, WorksState>((ref) {
  final apiService = ref.watch(kikoeruApiServiceProvider);
  final pageSize = ref.read(pageSizeProvider);
  final defaultSort = ref.read(defaultSortProvider);

  final notifier = WorksNotifier(
    apiService,
    ref,
    initialPageSize: pageSize,
    initialSortOption: defaultSort.order,
    initialSortDirection: defaultSort.direction,
  );

  ref.listen(pageSizeProvider, (previous, next) {
    if (previous != next) {
      notifier.updatePageSize(next);
    }
  });

  ref.listen(defaultSortProvider, (previous, next) {
    if (previous != next) {
      notifier.setSortOption(next.order);
      notifier.setSortDirection(next.direction);
    }
  });

  // 监听用户切换，自动刷新作品列表
  ref.listen(currentUserProvider, (previous, next) {
    // 只有当用户真正变化时才刷新（用户名或服务器地址不同）
    final prevUser = previous;
    final nextUser = next;
    if (prevUser?.name != nextUser?.name || prevUser?.host != nextUser?.host) {
      _log.captureOutput('[WorksProvider] User changed, refreshing works list');
      notifier.refresh();
    }
  });

  // 监听屏蔽列表变化，重新过滤
  ref.listen(blockedItemsProvider, (previous, next) {
    if (previous != next) {
      notifier.reapplyFilters();
    }
  });

  // 监听本地字幕库变化，当字幕筛选开启时重新过滤
  ref.listen(subtitleLibraryProvider, (previous, next) {
    if (previous != next && notifier.isSubtitleFilterActive) {
      notifier.reapplyFilters();
    }
  });

  return notifier;
});
