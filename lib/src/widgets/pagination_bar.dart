import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/app_localizations.dart';
import '../utils/page_size_options.dart';
import 'common_input_dialog.dart';

/// 通用分页控制栏组件
class PaginationBar extends StatefulWidget {
  /// 当前页码（从1开始）
  final int currentPage;

  /// 每页大小
  final int pageSize;

  /// 总条目数
  final int totalCount;

  /// 是否有更多数据
  final bool hasMore;

  /// 是否正在加载
  final bool isLoading;

  /// 上一页回调
  final VoidCallback? onPreviousPage;

  /// 下一页回调
  final VoidCallback? onNextPage;

  /// 跳转到指定页回调
  final void Function(int page)? onGoToPage;

  /// 滚动到顶部回调（可选）
  final VoidCallback? onScrollToTop;

  /// 到底提示文字
  final String? endMessage;

  /// 可选的每页数量；为空时不显示切换入口
  final List<int> pageSizeOptions;

  /// 用户切换每页数量时回调；为空时不显示切换入口
  final ValueChanged<int>? onPageSizeChanged;

  const PaginationBar({
    super.key,
    required this.currentPage,
    required this.pageSize,
    required this.totalCount,
    required this.hasMore,
    required this.isLoading,
    this.onPreviousPage,
    this.onNextPage,
    this.onGoToPage,
    this.onScrollToTop,
    this.endMessage,
    this.pageSizeOptions = kPageSizeOptions,
    this.onPageSizeChanged,
  });

  @override
  State<PaginationBar> createState() => _PaginationBarState();
}

class _PaginationBarState extends State<PaginationBar> {
  int get _maxPage => widget.totalCount > 0 && widget.pageSize > 0
      ? (widget.totalCount / widget.pageSize).ceil()
      : 1;

  /// 构建到底提示（不含外层容器，便于和每页数量入口共用底栏）
  Widget _buildEndMessageContent() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Text(
          widget.endMessage ?? S.of(context).reachedEnd,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _buildPageInfoRow() {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Text(
          S.of(context).pageNOfTotal(widget.currentPage, _maxPage),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            S.of(context).totalNItems(widget.totalCount),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ),
        if (widget.onPageSizeChanged != null) _buildPageSizeMenu(),
      ],
    );
  }

  /// 每页数量入口。只由调用方显式开启，避免影响其他复用此栏的页面。
  Widget _buildPageSizeMenu() {
    final enabled = !widget.isLoading;
    return PopupMenuButton<int>(
      enabled: enabled,
      tooltip: S.of(context).pageSizeSettings,
      onSelected: (value) {
        if (value != widget.pageSize) {
          widget.onPageSizeChanged?.call(value);
        }
      },
      itemBuilder: (context) => [
        for (final value in widget.pageSizeOptions)
          PopupMenuItem<int>(
            value: value,
            child: Text(S.of(context).pageSizeCurrent(value)),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              S.of(context).pageSizeCurrent(widget.pageSize),
              style: TextStyle(
                color: enabled
                    ? Theme.of(context).colorScheme.onSurface
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.arrow_drop_down,
              size: 16,
              color: enabled
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(
                      context,
                    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建分页按钮
  Widget _buildPageButton({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback? onPressed,
    bool iconOnRight = false,
  }) {
    final iconWidget = Icon(
      icon,
      size: 18,
      color: enabled
          ? Theme.of(context).colorScheme.onPrimaryContainer
          : Theme.of(
              context,
            ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
    );

    final textWidget = Text(
      label,
      style: TextStyle(
        fontSize: 13,
        color: enabled
            ? Theme.of(context).colorScheme.onPrimaryContainer
            : Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
      ),
    );

    return Material(
      color: enabled
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: enabled ? onPressed : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: iconOnRight
                ? [textWidget, const SizedBox(width: 4), iconWidget]
                : [iconWidget, const SizedBox(width: 4), textWidget],
          ),
        ),
      ),
    );
  }

  /// 构建页码跳转按钮
  Widget _buildPageJumpButton() {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: () => _showPageJumpDialog(),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.edit_location_alt,
                size: 18,
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 4),
              Text(
                S.of(context).jumpTo,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 显示页码跳转对话框
  Future<void> _showPageJumpDialog() async {
    final pageValue = await showCommonTextInputDialog(
      context,
      title: S.of(context).goToPageTitle,
      labelText: S.of(context).pageNumberRange(_maxPage),
      hintText: S.of(context).enterPageNumber,
      confirmLabel: S.of(context).jumpTo,
      initialValue: widget.currentPage.toString(),
      icon: Icons.find_in_page_outlined,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: (value) {
        if (value.isEmpty) return S.of(context).enterPageNumber;
        final page = int.tryParse(value);
        if (page == null || page < 1 || page > _maxPage) {
          return S.of(context).enterValidPageNumber(_maxPage);
        }
        return null;
      },
    );

    final targetPage = int.tryParse(pageValue ?? '');
    if (targetPage == null || !mounted) return;
    if (targetPage != widget.currentPage) {
      widget.onGoToPage?.call(targetPage);
      widget.onScrollToTop?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showPager = widget.totalCount > widget.pageSize;
    final showPageSize = widget.onPageSizeChanged != null;

    // 只有一页时也保留每页数量入口，否则用户必须回设置页才能改。
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showPager) _buildPageInfoRow() else _buildEndMessageContent(),
          if (!showPager && showPageSize) ...[
            const SizedBox(height: 10),
            _buildPageSizeMenu(),
          ],
          if (showPager) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildPageButton(
                  icon: Icons.chevron_left,
                  label: S.of(context).previousPage,
                  enabled: widget.currentPage > 1 && !widget.isLoading,
                  onPressed: widget.onPreviousPage,
                ),
                _buildPageJumpButton(),
                _buildPageButton(
                  label: S.of(context).nextPage,
                  icon: Icons.chevron_right,
                  enabled: widget.hasMore && !widget.isLoading,
                  iconOnRight: true,
                  onPressed: widget.onNextPage,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
