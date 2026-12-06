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
