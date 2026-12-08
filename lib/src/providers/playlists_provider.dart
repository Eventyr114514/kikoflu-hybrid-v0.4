import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:equatable/equatable.dart';

import '../models/playlist.dart';
import '../services/kikoeru_api_service.dart' hide kikoeruApiServiceProvider;
import '../services/local_source_service.dart';
import '../services/log_service.dart';
import '../utils/paged_collection.dart';
import 'auth_provider.dart';
import 'local_source_provider.dart';
import 'settings_provider.dart';

class PlaylistsState extends Equatable {
  final List<Playlist> playlists;
  final bool isLoading;
  final String? error;
  final String? loadMoreError;
  final int currentPage;
  final int totalCount;
  final bool hasMore;
  final int pageSize;
  final bool isRefreshing;
  final bool isLoadingMore;

  /// 本次列表来自本地快照（one 站不可达时）
  final bool fromSnapshot;
  final DateTime? snapshotAt;

  const PlaylistsState({
    this.playlists = const [],
    this.isLoading = false,
    this.error,
    this.loadMoreError,
    this.currentPage = 1,
    this.totalCount = 0,
    this.hasMore = true,
    this.pageSize = 20,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.fromSnapshot = false,
    this.snapshotAt,
  });

  PlaylistsState copyWith({
    List<Playlist>? playlists,
    bool? isLoading,
    String? error,
    String? loadMoreError,
    int? currentPage,
    int? totalCount,
    bool? hasMore,
    int? pageSize,
    bool? isRefreshing,
    bool? isLoadingMore,
    bool? fromSnapshot,
    DateTime? snapshotAt,
  }) {
    return PlaylistsState(
      playlists: playlists ?? this.playlists,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      loadMoreError: loadMoreError,
      currentPage: currentPage ?? this.currentPage,
      totalCount: totalCount ?? this.totalCount,
      hasMore: hasMore ?? this.hasMore,
      pageSize: pageSize ?? this.pageSize,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      fromSnapshot: fromSnapshot ?? this.fromSnapshot,
      snapshotAt: snapshotAt ?? this.snapshotAt,
    );
  }

  @override
  List<Object?> get props => [
        playlists,
        isLoading,
        error,
        loadMoreError,
        currentPage,
        totalCount,
        hasMore,
        pageSize,
        isRefreshing,
        isLoadingMore,
        fromSnapshot,
        snapshotAt,
      ];
}

class PlaylistSnapshotProgress {
  final String phase;
  final int current;
  final int total;
  final int worksCount;
  final String? currentName;
  final String message;

  const PlaylistSnapshotProgress({
    required this.phase,
    required this.current,
    required this.total,
    required this.worksCount,
    required this.message,
    this.currentName,
  });
}

class PlaylistSnapshotSyncResult {
  final int playlistCount;
  final int workCount;
  final int failedPlaylists;
  final DateTime savedAt;

  const PlaylistSnapshotSyncResult({
    required this.playlistCount,
    required this.workCount,
    required this.failedPlaylists,
    required this.savedAt,
  });
}

class PlaylistsNotifier extends StateNotifier<PlaylistsState> {
  final KikoeruApiService _apiService;
  final bool forceLocalOnly;
  final PagedRequestGate _requestGate = PagedRequestGate();
  static bool _autoSnapshotStarted = false;

  PlaylistsNotifier(
    this._apiService, {
    int initialPageSize = 20,
    this.forceLocalOnly = false,
  }) : super(PlaylistsState(pageSize: initialPageSize));

  void updatePageSize(int newSize) {
    if (state.pageSize == newSize) return;
    state = state.copyWith(pageSize: newSize);
    load(targetPage: 1, supersede: true);
  }

  Future<void> load({
    bool refresh = false,
    int? targetPage,
    bool append = false,
    bool supersede = false,
  }) async {
    if (forceLocalOnly) {
      await _loadSnapshotOnly();
      return;
    }
    final token = _requestGate.begin(supersede: supersede || refresh);
    if (token == null) return;
    final page = targetPage ?? state.currentPage;

    state = state.copyWith(
      isLoading: true,
      isRefreshing: false,
      isLoadingMore: append,
      error: null,
      loadMoreError: null,
      currentPage: page,
    );

    try {
      final result = await _apiService.getUserPlaylists(
        page: page,
        pageSize: state.pageSize,
        filterBy: 'all',
      ).timeout(const Duration(seconds: 8));

      // 解析播放列表
      final List<dynamic> rawList = result['playlists'] as List? ?? [];
      final playlists = rawList
          .map((item) => Playlist.fromJson(item as Map<String, dynamic>))
          .toList();
      if (!_requestGate.isCurrent(token)) return;

      // 获取分页信息
      final pagination = result['pagination'] as Map<String, dynamic>?;
      final totalCount = pagination?['totalCount'] ?? 0;
      final pageSize = pagination?['pageSize'] ?? state.pageSize;

      // 第一页成功：落成本地快照，供 one 站不可达时只读展示
      if (page == 1) {
        unawaited(LocalSourceService.instance.writeSnapshot(
          _snapshotName,
          {'playlists': rawList, 'totalCount': totalCount},
        ));
        // 联网时后台补一次「歌单内作品」全量快照，否则用户从没打开过
        // 的歌单在断网后只有名单、没有作品。只跑一次，失败不影响列表。
        if (!_autoSnapshotStarted && !forceLocalOnly) {
          _autoSnapshotStarted = true;
          unawaited(_autoFullSnapshot());
        }
      }

      // 计算是否有更多页
      final totalPages = totalCount > 0 ? (totalCount / pageSize).ceil() : 1;
      final hasMore = page < totalPages;
      final merged = mergePagedItems<Playlist, String>(
        existing: const [],
        incoming: playlists,
        idOf: (playlist) => playlist.id,
        replace: true,
      );

      state = state.copyWith(
        playlists: merged,
        totalCount: totalCount,
        hasMore: hasMore,
        isLoading: false,
        isRefreshing: false,
        isLoadingMore: false,
        currentPage: page,
        pageSize: pageSize,
        error: null,
        loadMoreError: null,
        fromSnapshot: false,
        snapshotAt: null,
      );
    } catch (e) {
      if (!_requestGate.isCurrent(token)) return;
      final message = e.toString();
      // 第一页就失败：尝试用本地快照兜底，让离线时歌单仍然可见
      if (page == 1 && !append) {
        final restored = await _restoreSnapshot();
        if (restored != null && _requestGate.isCurrent(token)) {
          logOutput('[PlaylistsProvider] one 站不可达，使用本地快照');
          state = state.copyWith(
            playlists: restored.playlists,
            totalCount: restored.playlists.length,
            hasMore: false,
            isLoading: false,
            isRefreshing: false,
            isLoadingMore: false,
            currentPage: 1,
            error: null,
            loadMoreError: null,
            fromSnapshot: true,
            snapshotAt: restored.savedAt,
          );
          return;
        }
      }
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        isLoadingMore: false,
        error: append ? null : message,
        loadMoreError: append ? message : null,
      );
    } finally {
      _requestGate.complete(token);
    }
  }

  static const String _snapshotName = 'playlists';

  Future<void> _loadSnapshotOnly() async {
    state = state.copyWith(
      isLoading: state.playlists.isEmpty,
      isRefreshing: false,
      isLoadingMore: false,
      error: null,
      loadMoreError: null,
    );
    final restored = await _restoreSnapshot();
    if (restored == null) {
      state = state.copyWith(
        isLoading: false,
        error: '离线状态：没有歌单列表快照。联网后执行“同步账号快照”即可离线浏览。',
        fromSnapshot: true,
      );
      return;
    }
    state = state.copyWith(
      playlists: restored.playlists,
      totalCount: restored.playlists.length,
      hasMore: false,
      isLoading: false,
      isRefreshing: false,
      isLoadingMore: false,
      currentPage: 1,
      error: null,
      loadMoreError: null,
      fromSnapshot: true,
      snapshotAt: restored.savedAt,
    );
  }

  Future<({List<Playlist> playlists, DateTime? savedAt})?>
      _restoreSnapshot() async {
    final data = await LocalSourceService.instance.readSnapshot(_snapshotName);
    if (data is! Map) return null;
    final rawList = data['playlists'];
    if (rawList is! List || rawList.isEmpty) return null;
    try {
      final playlists = rawList
          .whereType<Map>()
          .map((item) =>
              Playlist.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      if (playlists.isEmpty) return null;
      final savedAt =
          await LocalSourceService.instance.snapshotSavedAt(_snapshotName);
      return (playlists: playlists, savedAt: savedAt);
    } catch (e) {
      logOutput('[PlaylistsProvider] 快照解析失败: $e');
      return null;
    }
  }

  /// 后台补齐全部歌单的作品快照；不弹窗、不阻塞列表。
  Future<void> _autoFullSnapshot() async {
    try {
      final result = await syncFullSnapshot();
      logOutput(
        '[PlaylistsProvider] 后台快照完成：'
        '${result.playlistCount} 个歌单 / ${result.workCount} 部作品'
        '（失败 ${result.failedPlaylists} 个）',
      );
    } catch (e) {
      logOutput('[PlaylistsProvider] 后台快照跳过：$e');
    }
  }

  /// 完整同步：把所有歌单和每个歌单内的作品都写入本地快照。
  /// 这是离线时能浏览歌单内作品的关键；只写歌单名单是不够的。
  Future<PlaylistSnapshotSyncResult> syncFullSnapshot({
    void Function(PlaylistSnapshotProgress progress)? onProgress,
  }) async {
    final allRaw = <Map<String, dynamic>>[];
    final seenIds = <String>{};
    var page = 1;
    var totalCount = 0;

    while (page <= 100) {
      onProgress?.call(PlaylistSnapshotProgress(
        phase: 'playlists',
        current: page,
        total: totalCount > 0 ? ((totalCount / 50).ceil()) : 1,
        worksCount: allRaw.length,
        message: '正在读取歌单列表第 $page 页…',
      ));
      final result = await _apiService.getUserPlaylists(
        page: page,
        pageSize: 50,
        filterBy: 'all',
      );
      final rawList = result['playlists'] as List? ?? [];
      final pagination = result['pagination'] as Map<String, dynamic>?;
      totalCount = pagination?['totalCount'] as int? ?? totalCount;
      var addedThisPage = 0;
      for (final item in rawList) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = map['id']?.toString() ?? '';
        if (id.isEmpty || !seenIds.add(id)) continue;
        allRaw.add(map);
        addedThisPage++;
      }
      if (rawList.isEmpty ||
          addedThisPage == 0 ||
          (totalCount > 0 && allRaw.length >= totalCount)) {
        break;
      }
      page++;
    }

    if (allRaw.isEmpty) {
      throw Exception('one 站没有返回任何歌单');
    }

    final okList = await LocalSourceService.instance.writeSnapshot(
      _snapshotName,
      {'playlists': allRaw, 'totalCount': allRaw.length},
    );
    if (!okList) throw Exception('歌单列表快照写入失败');

    final allPlaylists = allRaw
        .map((raw) => Playlist.fromJson(Map<String, dynamic>.from(raw)))
        .toList(growable: false);

    // 离线快照只保留本地已入库作品：未入库的远程条目没有本地详情/音轨，
    // 放进去只会让用户点到 404，所以同步时就用本地 id 过滤。
    final localIds = await LocalSourceService.instance.localWorkIds();
    var totalWorks = 0;
    var failedPlaylists = 0;
    for (var i = 0; i < allPlaylists.length; i++) {
      final playlist = allPlaylists[i];
      onProgress?.call(PlaylistSnapshotProgress(
        phase: 'works',
        current: i + 1,
        total: allPlaylists.length,
        worksCount: totalWorks,
        currentName: playlist.name,
        message: '正在同步《${playlist.name}》的作品…',
      ));

      try {
        final rawWorks = await _fetchAllPlaylistWorks(playlist.id);
        final visibleWorks = localIds == null
            ? rawWorks
            : rawWorks.where((work) {
                final id = work['id'];
                return id is num && localIds.contains(id.toInt());
              }).toList(growable: false);
        totalWorks += visibleWorks.length;
        final ok = await LocalSourceService.instance.writeSnapshot(
          LocalSourceService.playlistWorksSnapshotName(playlist.id),
          {
            'metadata': playlist.toJson(),
            'works': visibleWorks,
            'totalCount': visibleWorks.length,
          },
        );
        if (!ok) failedPlaylists++;
      } catch (e) {
        failedPlaylists++;
        logOutput('[PlaylistsProvider] 同步歌单 ${playlist.id} 失败: $e');
      }
    }

    state = state.copyWith(
      playlists: allPlaylists,
      totalCount: allPlaylists.length,
      hasMore: false,
      currentPage: 1,
      isLoading: false,
      isRefreshing: false,
      isLoadingMore: false,
      error: null,
      loadMoreError: null,
      fromSnapshot: false,
    );

    onProgress?.call(PlaylistSnapshotProgress(
      phase: 'done',
      current: allPlaylists.length,
      total: allPlaylists.length,
      worksCount: totalWorks,
      message: '同步完成',
    ));
    return PlaylistSnapshotSyncResult(
      playlistCount: allPlaylists.length,
      workCount: totalWorks,
      failedPlaylists: failedPlaylists,
      savedAt: DateTime.now(),
    );
  }

  Future<List<Map<String, dynamic>>> _fetchAllPlaylistWorks(
    String playlistId,
  ) async {
    final all = <Map<String, dynamic>>[];
    final seen = <int>{};
    var page = 1;
    var totalCount = 0;
    while (page <= 100) {
      final result = await _apiService.getPlaylistWorks(
        playlistId: playlistId,
        page: page,
        pageSize: 50,
      );
      final rawList = result['works'] as List? ?? [];
      final pagination = result['pagination'] as Map<String, dynamic>?;
      totalCount = pagination?['totalCount'] as int? ?? totalCount;
      var added = 0;
      for (final item in rawList) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = map['id'];
        final workId = id is num ? id.toInt() : null;
        if (workId == null) continue;
        if (!seen.add(workId)) continue;
        all.add(map);
        added++;
      }
      if (rawList.isEmpty ||
          added == 0 ||
          (totalCount > 0 && all.length >= totalCount)) {
        break;
      }
      page++;
    }
    return all;
  }

  // 跳转到指定页
  Future<void> goToPage(int page) async {
    if (page < 1 || state.isLoading) return;
    await load(targetPage: page);
  }

  // 上一页
  Future<void> previousPage() async {
    if (state.currentPage > 1) {
      final prevPage = state.currentPage - 1;
      await load(targetPage: prevPage);
    }
  }

  // 下一页
  Future<void> nextPage() async {
    if (!state.hasMore || state.isRefreshing) return;
    await load(targetPage: state.currentPage + 1);
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isRefreshing) return;
    await load(targetPage: state.currentPage + 1);
  }

  /// 删除播放列表
  /// 根据播放列表的所有者和类型自动选择合适的删除API
  Future<void> deletePlaylist(
    Playlist playlist,
    String currentUserName,
  ) async {
    try {
      // 判断是否为当前用户创建的播放列表
      final isOwner = playlist.userName == currentUserName;

      if (isOwner) {
        // 如果是系统播放列表，不允许删除
        if (playlist.isSystemPlaylist) {
          throw Exception('系统播放列表不能删除');
        }
        // 使用删除API删除自己创建的播放列表
        await _apiService.deletePlaylist(playlist.id);
      } else {
        // 使用取消收藏API删除别人的播放列表
        await _apiService.removeLikePlaylist(playlist.id);
      }

      // 删除成功后刷新列表
      await refresh();
    } catch (e) {
      rethrow;
    }
  }

  Future<void> refresh() => load(
        targetPage: state.currentPage,
        supersede: true,
      );
}

final playlistsProvider =
    StateNotifierProvider<PlaylistsNotifier, PlaylistsState>((ref) {
  final apiService = ref.watch(kikoeruApiServiceProvider);
  final pageSize = ref.read(pageSizeProvider);
  final forceLocalOnly = ref.watch(forceLocalOnlyProvider);
  final notifier = PlaylistsNotifier(
    apiService,
    initialPageSize: pageSize,
    forceLocalOnly: forceLocalOnly,
  );

  ref.listen(pageSizeProvider, (previous, next) {
    if (previous != next) {
      notifier.updatePageSize(next);
    }
  });

  // 监听用户切换，自动刷新播放列表
  ref.listen(currentUserProvider, (previous, next) {
    final prevUser = previous;
    final nextUser = next;
    if (prevUser?.name != nextUser?.name || prevUser?.host != nextUser?.host) {
      logOutput('[PlaylistsProvider] User changed, refreshing playlists');
      notifier.refresh();
    }
  });

  // 启动后后台同步一次：在线时刷新本地快照，离线时快照就是可见内容
  Future<void>.delayed(const Duration(seconds: 3), () {
    try {
      notifier.refresh();
    } catch (e) {
      logOutput('[PlaylistsProvider] 启动同步失败: $e');
    }
  });

  return notifier;
});
