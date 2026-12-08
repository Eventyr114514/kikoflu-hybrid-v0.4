import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/works_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/local_source_provider.dart';
import '../providers/auth_provider.dart';
import '../services/local_source_service.dart';
import '../services/proxy_config.dart';
import '../services/diag_log.dart';
import '../widgets/task_progress_dialog.dart';
import '../utils/scroll_optimization.dart';
import '../widgets/sort_dialog.dart';
import '../widgets/works_grid_view.dart';
import '../widgets/virtualized_sliver_collection.dart';
import '../utils/snackbar_util.dart';
import '../widgets/floating_feed_toolbar.dart';
import '../../l10n/app_localizations.dart';
import '../widgets/download_fab.dart';
import '../models/sort_options.dart';
import '../utils/subtitle_filter.dart';
import '../utils/l10n_extensions.dart';
import '../utils/system_ui_style.dart';
import '../utils/ui_tokens.dart';
import '../widgets/async_state_view.dart';
import 'startup_features_dialog.dart';

class WorksScreen extends ConsumerStatefulWidget {
  const WorksScreen({super.key});

  @override
  ConsumerState<WorksScreen> createState() => _WorksScreenState();
}

class _WorksScreenState extends ConsumerState<WorksScreen>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  int _slideDirection = 0;
  bool _smartRefreshing = false;
  bool _startupScanRunning = false;
  final Map<DisplayMode, double> _scrollPositions = {
    for (final mode in DisplayMode.values) mode: 0.0,
  };

  @override
  bool get wantKeepAlive => true; // 保持状态不被销毁

  @override
  void initState() {
    super.initState();
    // 只在首次加载时获取数据，如果已有数据则不重新加载
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final worksState = ref.read(worksProvider);
      if (worksState.works.isEmpty) {
        ref.read(worksProvider.notifier).loadWorks(refresh: true);
      }
      unawaited(_runStartupScan());
    });
  }

  /// 顶栏刷新：
  /// - 在线模式：重读系统代理 → 探 one 站（成功/超时写入弹窗）→ 扫本地库；
  /// - 仅本地模式：不碰 one 站，直接扫本地库；
  /// 两种模式都使用同一个扫描服务和同一个进度/结果弹窗。
  Future<bool> _probeOneStation(TaskProgressController controller) async {
    controller.update(phase: '连接 one 站', message: '正在用当前网络状态连接 one 站…');
    await ProxyConfig.refreshSystemProxy();
    final sw = Stopwatch()..start();
    try {
      await ref
          .read(kikoeruApiServiceProvider)
          .getWorks(page: 1, pageSize: 1)
          .timeout(const Duration(seconds: 8));
      controller.update(
        phase: 'one 站可用',
        message: 'one 站连接成功（${sw.elapsedMilliseconds}ms）',
      );
      return true;
    } catch (e) {
      controller.update(
        phase: 'one 站不可用',
        message: 'one 站连接失败/超时（${sw.elapsedMilliseconds}ms），已切本地库',
      );
      DiagLog.add('[refresh] one 站探活失败: $e');
      return false;
    }
  }

  Future<void> _smartRefresh() async {
    if (_smartRefreshing) return;
    setState(() => _smartRefreshing = true);
    final localOnly = ref.read(forceLocalOnlyProvider);
    final controller = showTaskProgress(
      context,
      title: localOnly ? '扫描本地库' : '刷新首页',
    );
    try {
      final service = LocalSourceService.instance;
      service.invalidate();
      final proxyOk = localOnly ? null : await _probeOneStation(controller);

      controller.update(phase: '扫描本地库', message: '正在扫描新入库文件…');
      final result = await service.scanLibrary(
        onProgress: controller.applyScan,
      );

      if (!result.success) {
        controller.fail(
          '${result.message}${result.error == null ? '' : '：${result.error}'}',
        );
        DiagLog.add('[refresh] 扫描失败: ${result.error ?? result.message}');
        return;
      }

      controller.update(phase: '刷新列表', message: '扫描完成，正在重新加载首页…');
      await ref.read(worksProvider.notifier).refresh(resetPage: true);

      final totalText = result.totalAfter < 0 ? '?' : '${result.totalAfter}';
      final summary = result.added > 0
          ? '新增 ${result.added} 部，当前 $totalText 部'
          : '无新增，当前 $totalText 部';
      final remoteSummary = proxyOk == null
          ? '仅本地'
          : (proxyOk ? 'one 站可用' : 'one 站超时，已切本地');
      controller.finish(message: '$remoteSummary · $summary');
      DiagLog.add(
        '[refresh] localOnly=$localOnly added=${result.added} '
        'total=${result.totalAfter} remoteOk=${proxyOk ?? 'skip'}',
      );
    } catch (e) {
      controller.fail('刷新失败：$e');
      DiagLog.add('[refresh] 异常: $e');
    } finally {
      if (mounted) setState(() => _smartRefreshing = false);
    }
  }

  /// 启动扫一次库（不常驻监听）。有新增才刷新列表；
  /// 扫描期间同样显示进度弹窗，结束时汇报新增/总数（用户要求所有入库可见）。
  Future<void> _runStartupScan() async {
    if (_startupScanRunning || LocalSourceService.startupScanStarted) return;
    // 首次启动的「功能一览」可能还开着；等它关闭再弹扫描进度，避免叠窗。
    while (StartupFeaturesDialog.isShowing && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted) return;
    _startupScanRunning = true;
    final controller = showTaskProgress(context, title: '检查本地库');
    try {
      controller.update(phase: '准备扫描', message: '正在检查本地文件与库状态…');
      final result = await LocalSourceService.instance.scanOnceForNewWorks(
        onProgress: controller.applyScan,
      );
      if (!mounted) return;
      if (result == null) {
        controller.fail('本地服务未就绪，已跳过启动扫描');
        return;
      }
      if (!result.success) {
        controller.fail(
          '${result.message}${result.error == null ? '' : '：${result.error}'}',
        );
        return;
      }
      await ref.read(worksProvider.notifier).refresh();
      if (!mounted) return;
      final total = result.totalAfter < 0 ? '?' : '${result.totalAfter}';
      controller.finish(
        message: result.added > 0
            ? '新增 ${result.added} 部，当前 $total 部'
            : '无新增，当前 $total 部',
      );
    } catch (e) {
      controller.fail('启动扫描失败：$e');
      DiagLog.add('[scan] 启动扫描异常: $e');
    } finally {
      _startupScanRunning = false;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _showSortDialog(BuildContext context) {
    final displayMode = ref.read(worksProvider).displayMode;
    final isRecommendMode =
        displayMode == DisplayMode.popular ||
        displayMode == DisplayMode.recommended;

    if (isRecommendMode) {
      SnackBarUtil.showInfo(
        context,
        displayMode == DisplayMode.popular
            ? S.of(context).popularNoSort
            : S.of(context).recommendedNoSort,
      );
      return;
    }

    final state = ref.read(worksProvider);
    showDialog(
      context: context,
      builder: (context) => CommonSortDialog(
        currentOption: state.sortOption,
        currentDirection: state.sortDirection,
        availableOptions: SortOrder.values
            .where((option) => option != SortOrder.updatedAt)
            .toList(),
        onSort: (option, direction) {
          ref.read(worksProvider.notifier).setSortOption(option);
          ref.read(worksProvider.notifier).setSortDirection(direction);
        },
        autoClose: true,
      ),
    );
  }

  IconData _getLayoutIcon(LayoutType layoutType) {
    switch (layoutType) {
      case LayoutType.bigGrid:
        return Icons.grid_3x3;
      case LayoutType.smallGrid:
        return Icons.view_list;
      case LayoutType.list:
        return Icons.view_agenda;
    }
  }

  String _getLayoutTooltip(LayoutType layoutType) {
    switch (layoutType) {
      case LayoutType.bigGrid:
        return S.of(context).switchToSmallGrid;
      case LayoutType.smallGrid:
        return S.of(context).switchToList;
      case LayoutType.list:
        return S.of(context).switchToLargeGrid;
    }
  }

  IconData _getSubtitleFilterIcon(int subtitleFilter) {
    final mode = SubtitleFilterMode.fromValue(subtitleFilter);
    return mode == SubtitleFilterMode.withSubtitles
        ? Icons.closed_caption
        : Icons.closed_caption_disabled;
  }

  void _changeDisplayMode(DisplayMode mode) {
    final currentMode = ref.read(worksProvider).displayMode;
    if (currentMode == mode) return;

    if (_scrollController.hasClients) {
      _scrollPositions[currentMode] = _scrollController.offset;
    }

    ref.read(worksProvider.notifier).setDisplayMode(mode);
  }

  void _restoreScrollPosition(DisplayMode mode) {
    final targetOffset = _scrollPositions[mode] ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final safeMax = maxExtent.isFinite ? maxExtent : targetOffset;
      final clamped = targetOffset.clamp(0.0, safeMax).toDouble();
      _scrollController.jumpTo(clamped);
    });
  }

  void _handleSwipe(DragEndDetails details) {
    if (details.primaryVelocity == null) return;

    final velocity = details.primaryVelocity!;
    final worksState = ref.read(worksProvider);

    // Sensitivity threshold
    if (velocity.abs() < 500) return;

    if (velocity < 0) {
      // Swipe Left (Next Tab)
      if (worksState.displayMode == DisplayMode.all) {
        _changeDisplayMode(DisplayMode.popular);
      } else if (worksState.displayMode == DisplayMode.popular) {
        _changeDisplayMode(DisplayMode.recommended);
      }
    } else {
      // Swipe Right (Previous Tab)
      if (worksState.displayMode == DisplayMode.recommended) {
        _changeDisplayMode(DisplayMode.popular);
      } else if (worksState.displayMode == DisplayMode.popular) {
        _changeDisplayMode(DisplayMode.all);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // 必须调用以保持状态
    ref.listen<WorksState>(worksProvider, (previous, next) {
      if (!mounted) return;
      if (previous == null) return;
      if (previous.displayMode == next.displayMode) return;

      final prevIndex = DisplayMode.values.indexOf(previous.displayMode);
      final nextIndex = DisplayMode.values.indexOf(next.displayMode);

      setState(() {
        _slideDirection = nextIndex >= prevIndex ? 1 : -1;
      });

      _restoreScrollPosition(next.displayMode);
    });
    final worksState = ref.watch(worksProvider);
    final isRecommendMode =
        worksState.displayMode == DisplayMode.popular ||
        worksState.displayMode == DisplayMode.recommended;

    final horizontalPadding = FloatingToolbarLayout.horizontalPadding(context);
    final topPadding = MediaQuery.paddingOf(context).top;
    final toolbarTop = topPadding + 8;
    final contentTopPadding = toolbarTop + 56;
    final systemOverlayStyle = transparentSystemBarsForBrightness(
      Theme.of(context).brightness,
    );

    return AnnotatedRegion(
      value: systemOverlayStyle,
      child: Scaffold(
        floatingActionButton: const DownloadFab(),
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onHorizontalDragEnd: _handleSwipe,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) {
                    final direction = _slideDirection == 0
                        ? 0.0
                        : (_slideDirection > 0 ? 0.12 : -0.12);
                    final offsetAnimation = Tween<Offset>(
                      begin: Offset(direction, 0),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: offsetAnimation,
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(worksState.displayMode),
                    child: _buildBody(
                      worksState,
                      EdgeInsets.fromLTRB(
                        horizontalPadding,
                        contentTopPadding,
                        horizontalPadding,
                        horizontalPadding,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ProgressiveTopScrim(height: topPadding + 72),
            ),
            Positioned(
              top: toolbarTop,
              left: horizontalPadding,
              right: horizontalPadding,
              child: FloatingFeedToolbar(
                collapseModesWhenNeeded: false,
                modeActions: _buildModeActions(context, worksState),
                toolActions: _buildToolActions(
                  context,
                  worksState,
                  isRecommendMode: isRecommendMode,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<FloatingFeedModeAction> _buildModeActions(
    BuildContext context,
    WorksState worksState,
  ) {
    return [
      FloatingFeedModeAction(
        icon: Icons.grid_view,
        label: S.of(context).displayModeAll,
        isSelected: worksState.displayMode == DisplayMode.all,
        onPressed: () => _changeDisplayMode(DisplayMode.all),
      ),
      FloatingFeedModeAction(
        icon: Icons.local_fire_department,
        label: S.of(context).displayModePopular,
        isSelected: worksState.displayMode == DisplayMode.popular,
        onPressed: () => _changeDisplayMode(DisplayMode.popular),
      ),
      FloatingFeedModeAction(
        icon: Icons.auto_awesome,
        label: S.of(context).displayModeRecommended,
        isSelected: worksState.displayMode == DisplayMode.recommended,
        onPressed: () => _changeDisplayMode(DisplayMode.recommended),
      ),
      FloatingFeedModeAction(
        icon: ref.watch(forceLocalOnlyProvider)
            ? Icons.check_circle
            : Icons.radio_button_unchecked,
        label: '仅本地',
        isSelected: ref.watch(forceLocalOnlyProvider),
        onPressed: _toggleLocalOnly,
      ),
      FloatingFeedModeAction(
        icon: Icons.refresh,
        label: '刷新',
        isSelected: false,
        onPressed: () {
          if (!_smartRefreshing) _smartRefresh();
        },
      ),
    ];
  }

  /// 首页顶部的「仅本地」勾选项：和设置页的开关是同一个偏好，
  /// 切换后立刻重载列表（仅本地时完全不请求 one 站）。
  Future<void> _toggleLocalOnly() async {
    final notifier = ref.read(forceLocalOnlyProvider.notifier);
    final next = !ref.read(forceLocalOnlyProvider);
    await notifier.setEnabled(next);
    await ref.read(worksProvider.notifier).refresh();
    if (!mounted) return;
    SnackBarUtil.showInfo(context, next ? '已切换到仅本地库' : '已回到在线 + 本地合并');
  }

  List<FloatingFeedToolAction> _buildToolActions(
    BuildContext context,
    WorksState worksState, {
    required bool isRecommendMode,
  }) {
    final subtitleMode = SubtitleFilterMode.fromValue(
      worksState.subtitleFilter,
    );
    return [
      FloatingFeedToolAction(
        icon: _getLayoutIcon(worksState.layoutType),
        tooltip: _getLayoutTooltip(worksState.layoutType),
        onPressed: () => ref.read(worksProvider.notifier).toggleLayoutType(),
      ),
      FloatingFeedToolAction(
        icon: _getSubtitleFilterIcon(worksState.subtitleFilter),
        tooltip: subtitleMode.localizedTooltip(context),
        isSelected: subtitleMode.isActive,
        onPressed: () =>
            ref.read(worksProvider.notifier).toggleSubtitleFilter(),
      ),
      FloatingFeedToolAction(
        icon: Icons.sort,
        tooltip: isRecommendMode
            ? S.of(context).recommendedNoSort
            : S.of(context).sort,
        onPressed: isRecommendMode ? null : () => _showSortDialog(context),
      ),
    ];
  }

  Widget _buildBody(WorksState worksState, EdgeInsetsGeometry padding) {
    final grid = _buildLayoutView(worksState, padding);
    final offline = ref.watch(offlineModeProvider);
    if (!offline) return grid;

    // 离线时给一条明确的提示：内容来自本地库，不是「加载失败」。
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          // 顶部悬浮工具栏会压在内容上，提示条要往下让开它。
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top + 60,
            left: 12,
            right: 12,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.6,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off,
                  size: 14,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '离线模式 · 正在显示本地音声库（共 ${worksState.totalCount} 部）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: grid),
      ],
    );
  }

  Widget _buildLayoutView(WorksState worksState, EdgeInsetsGeometry padding) {
    final notifier = ref.read(worksProvider.notifier);
    return WorksGridView(
      works: worksState.works,
      layoutType: worksState.layoutType,
      scrollController: _scrollController,
      padding: padding,
      physics: ScrollOptimization.physics,
      isLoading: worksState.isLoading,
      isRefreshing: worksState.isLoading && worksState.works.isNotEmpty,
      isLoadingMore: worksState.isLoadingMore,
      hasMore: worksState.hasMore,
      error: worksState.error,
      loadMoreError: null,
      onLoadMore: worksState.displayMode == DisplayMode.all
          ? null
          : notifier.loadMore,
      onRetry: notifier.refresh,
      onRefresh: worksState.works.isEmpty ? null : notifier.refresh,
      pagination: worksState.displayMode == DisplayMode.all
          ? VirtualizedPagination(
              currentPage: worksState.currentPage,
              pageSize: worksState.pageSize,
              totalCount: worksState.totalCount,
              hasMore: worksState.hasMore,
              isLoading: worksState.isLoading || worksState.isRefreshing,
              onPreviousPage: notifier.previousPage,
              onNextPage: notifier.nextPage,
              onGoToPage: notifier.goToPage,
              pageSizeOptions: PageSizeNotifier.availableSizes,
              onPageSizeChanged: (size) {
                ref.read(pageSizeProvider.notifier).updatePageSize(size);
              },
              nextPageOnOverscroll: true,
              scrollDuration: const Duration(milliseconds: 500),
              scrollCurve: Curves.easeInOut,
              extraBuilder: worksState.rawWorks.length > worksState.works.length
                  ? (context) => Text(
                      S
                          .of(context)
                          .pageExcludedNWorks(
                            worksState.rawWorks.length -
                                worksState.works.length,
                          ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    )
                  : null,
            )
          : null,
      showEndMessage:
          worksState.displayMode != DisplayMode.all && worksState.isLastPage,
      loadingBuilder: (context) => AsyncStateView(
        icon: const CircularProgressIndicator(),
        message: Text(S.of(context).loading),
        iconToTitleSpacing: UiSpacing.large,
      ),
      errorBuilder: (context, error, retry) => AsyncStateView(
        icon: Icon(
          Icons.error_outline,
          size: 64,
          color: Theme.of(context).colorScheme.error,
        ),
        title: Text(
          S.of(context).loadFailed,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        message: Text(
          error.toString(),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        action: ElevatedButton.icon(
          onPressed: retry,
          icon: const Icon(Icons.refresh),
          label: Text(S.of(context).retry),
        ),
      ),
      emptyBuilder: (context) => AsyncStateView(
        icon: Icon(
          Icons.audiotrack,
          size: 64,
          color: Theme.of(context).colorScheme.outline,
        ),
        title: Text(
          S.of(context).noWorks,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        message: Text(
          S.of(context).checkNetworkOrRetry,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      endBuilder: (context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  S.of(context).reachedEnd,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            if (worksState.rawWorks.length > worksState.works.length) ...[
              const SizedBox(height: 8),
              Text(
                S
                    .of(context)
                    .excludedNWorks(
                      worksState.rawWorks.length - worksState.works.length,
                    ),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
