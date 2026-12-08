import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../models/work.dart';
import 'work_detail_section_title.dart';

class WorkReleaseDateSection extends StatelessWidget {
  const WorkReleaseDateSection({super.key, this.release, this.visible = true});

  final String? release;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    if (!visible || release == null || release!.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkDetailSectionTitle(S.of(context).releaseDate),
        const SizedBox(height: 8),
        Text(
          release!.split('T').first,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// 入库日（本地）/ 收录日（one 站）与单部刷新入口。
///
/// 两个日期同时显示，当前播放音源对应的日期高亮；没有对应作品或
/// 服务端没有返回日期时显示 `/`。
class WorkLibraryDatesSection extends StatelessWidget {
  const WorkLibraryDatesSection({
    super.key,
    required this.localCreatedAt,
    required this.oneStationCreatedAt,
    required this.preferLocalSource,
    required this.oneStationAvailable,
    required this.onRefresh,
    this.refreshing = false,
  });

  final String? localCreatedAt;
  final String? oneStationCreatedAt;
  final bool preferLocalSource;
  final bool oneStationAvailable;
  final VoidCallback onRefresh;
  final bool refreshing;

  String _date(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '/';
    final value = raw.trim();
    final parsed = DateTime.tryParse(value);
    if (parsed != null) {
      final local = parsed.isUtc ? parsed.toLocal() : parsed;
      return '${local.year.toString().padLeft(4, '0')}-'
          '${local.month.toString().padLeft(2, '0')}-'
          '${local.day.toString().padLeft(2, '0')}';
    }
    final head = value.split('T').first.split(' ').first;
    return head.isEmpty ? '/' : head;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final localDate = localCreatedAt == null || localCreatedAt!.trim().isEmpty
        ? '/'
        : _date(localCreatedAt);
    final oneDate = !oneStationAvailable
        ? '/'
        : (oneStationCreatedAt == null || oneStationCreatedAt!.trim().isEmpty
            ? '未提供'
            : _date(oneStationCreatedAt));
    final localActive = preferLocalSource && localDate != '/';
    final oneActive = !preferLocalSource && oneDate != '/' && oneDate != '未提供';

    Widget tile({
      required String label,
      required String value,
      required bool active,
      required IconData icon,
      required String tooltip,
    }) {
      return Tooltip(
        message: tooltip,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 172,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? scheme.primary.withValues(alpha: 0.08)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? scheme.primary.withValues(alpha: 0.55)
                  : scheme.outlineVariant.withValues(alpha: 0.45),
              width: active ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: active ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color:
                              active ? scheme.primary : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  if (active) ...[
                    const Spacer(),
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 5),
              Text(
                value,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: value == '/'
                          ? scheme.onSurfaceVariant.withValues(alpha: 0.65)
                          : scheme.onSurface,
                    ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkDetailSectionTitle('入库 / 收录'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            tile(
              label: '入库日',
              value: localDate,
              active: localActive,
              icon: Icons.inventory_2_outlined,
              tooltip: '本地 Kikoeru 入库时间',
            ),
            tile(
              label: '收录日',
              value: oneDate,
              active: oneActive,
              icon: Icons.cloud_outlined,
              tooltip: oneStationAvailable
                  ? 'one 站收录时间（接口未返回时显示 /）'
                  : 'one 站未收录',
            ),
            FilledButton.tonalIcon(
              onPressed: refreshing ? null : onRefresh,
              icon: refreshing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
              label: const Text('刷新'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          preferLocalSource
              ? '当前使用本地音源，刷新会重扫该作品文件夹'
              : '当前使用 one 站音源，刷新会重新拉取在线详情',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class OtherLanguageEditionsSection extends StatelessWidget {
  const OtherLanguageEditionsSection({
    super.key,
    this.editions,
    this.onEditionSelected,
    this.footer,
    this.forceVisible = false,
  });

  final List<OtherLanguageEdition>? editions;
  final ValueChanged<OtherLanguageEdition>? onEditionSelected;

  /// 标题和版本 chip 下方的附加内容（例如播放音源开关）。
  final Widget? footer;

  /// 没有其他语言版本时也显示本栏，用于承载 [footer]。
  final bool forceVisible;

  bool get _hasEditions => editions != null && editions!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    if (!_hasEditions && !forceVisible) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkDetailSectionTitle(S.of(context).otherEditions),
        const SizedBox(height: 8),
        if (_hasEditions)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: editions!.map((edition) {
              return _OtherLanguageEditionChip(
                edition: edition,
                onTap: onEditionSelected == null
                    ? null
                    : () => onEditionSelected!(edition),
              );
            }).toList(),
          ),
        if (footer != null) ...[
          if (_hasEditions) const SizedBox(height: 10),
          footer!,
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

/// 本地源 / one站源二选一开关。
///
/// 默认选中本地源；one 站不可用时只保留本地源选项。
class PlaybackSourceToggle extends StatelessWidget {
  const PlaybackSourceToggle({
    super.key,
    required this.preferLocalSource,
    required this.onChanged,
    this.oneStationAvailable = true,
  });

  final bool preferLocalSource;
  final ValueChanged<bool> onChanged;
  final bool oneStationAvailable;

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    final oneStationChip = ChoiceChip(
      key: const ValueKey('playback-source-one-station'),
      label: Text(l10n.oneStationSourceOption),
      selected: !preferLocalSource,
      onSelected: oneStationAvailable ? (_) => onChanged(false) : null,
      visualDensity: VisualDensity.compact,
    );

    return Container(
      key: const ValueKey('playback-source-toggle'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Icon(
            Icons.headphones_outlined,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          Text(
            l10n.playbackSource,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          ChoiceChip(
            key: const ValueKey('playback-source-local'),
            label: Text(l10n.localSourceOption),
            selected: preferLocalSource,
            onSelected: (_) => onChanged(true),
            visualDensity: VisualDensity.compact,
          ),
          if (oneStationAvailable)
            oneStationChip
          else
            Tooltip(message: l10n.oneStationUnavailable, child: oneStationChip),
        ],
      ),
    );
  }
}

class _OtherLanguageEditionChip extends StatelessWidget {
  const _OtherLanguageEditionChip({required this.edition, this.onTap});

  final OtherLanguageEdition edition;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: colorScheme.secondaryContainer.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.translate,
              size: 14,
              color: colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 4),
            Text(
              '「${edition.lang}」',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
