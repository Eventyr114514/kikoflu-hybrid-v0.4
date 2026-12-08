import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:real_liquid_glass/real_liquid_glass.dart';

import '../../l10n/app_localizations.dart';
import '../providers/settings_provider.dart';
import '../providers/theme_provider.dart';
import '../utils/card_footer_palette.dart';
import '../widgets/radio_option_group.dart';
import '../widgets/settings_section.dart';

class ThemeSettingsScreen extends ConsumerWidget {
  const ThemeSettingsScreen({super.key});

  Future<void> _resetToDefault(BuildContext context, WidgetRef ref) async {
    await confirmAndRestoreSettingsDefaults(
      context: context,
      restore: () async {
        await Future.wait([
          ref.read(themeSettingsProvider.notifier).resetToDefault(),
          ref.read(liquidGlassNavigationProvider.notifier).resetToDefault(),
          ref.read(fallbackGlassTransparencyProvider.notifier).resetToDefault(),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeSettings = ref.watch(themeSettingsProvider);
    final useLiquidGlass = ref.watch(liquidGlassNavigationProvider);
    final fallbackGlassTransparency = ref.watch(
      fallbackGlassTransparencyProvider,
    );

    return SettingsSubpageScaffold(
      title: S.of(context).themeSettings,
      onRestoreDefaults: () => _resetToDefault(context, ref),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 主题模式选择
          SettingsSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    S.of(context).themeMode,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                RadioOptionGroup<AppThemeMode>(
                  groupValue: themeSettings.themeMode,
                  options: [
                    RadioOption(
                      value: AppThemeMode.system,
                      title: Text(S.of(context).themeModeSystem),
                      subtitle: Text(S.of(context).themeModeSystemDesc),
                    ),
                    RadioOption(
                      value: AppThemeMode.light,
                      title: Text(S.of(context).themeModeLight),
                      subtitle: Text(S.of(context).themeModeLightDesc),
                    ),
                    RadioOption(
                      value: AppThemeMode.dark,
                      title: Text(S.of(context).themeModeDark),
                      subtitle: Text(S.of(context).themeModeDarkDesc),
                    ),
                  ],
                  onChanged: (value) {
                    ref
                        .read(themeSettingsProvider.notifier)
                        .setThemeMode(value);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 颜色方案选择
          SettingsSectionCard(
            child: RadioGroup<ColorSchemeType>(
              groupValue: themeSettings.colorSchemeType,
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(themeSettingsProvider.notifier)
                      .setColorSchemeType(value);
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      S.of(context).colorTheme,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  _buildColorSchemeOption(
                    context,
                    ref,
                    themeSettings,
                    ColorSchemeType.oceanBlue,
                    S.of(context).colorSchemeOceanBlue,
                    S.of(context).colorSchemeOceanBlueDesc,
                    const Color(0xFF146683),
                  ),
                  _buildColorSchemeOption(
                    context,
                    ref,
                    themeSettings,
                    ColorSchemeType.sakuraPink,
                    S.of(context).colorSchemeSakuraPink,
                    S.of(context).colorSchemeSakuraPinkDesc,
                    const Color(0xFFB4276E),
                  ),
                  _buildColorSchemeOption(
                    context,
                    ref,
                    themeSettings,
                    ColorSchemeType.sunsetOrange,
                    S.of(context).colorSchemeSunsetOrange,
                    S.of(context).colorSchemeSunsetOrangeDesc,
                    const Color(0xFF904D00),
                  ),
                  _buildColorSchemeOption(
                    context,
                    ref,
                    themeSettings,
                    ColorSchemeType.lavenderPurple,
                    S.of(context).colorSchemeLavenderPurple,
                    S.of(context).colorSchemeLavenderPurpleDesc,
                    const Color(0xFF6750A4),
                  ),
                  _buildColorSchemeOption(
                    context,
                    ref,
                    themeSettings,
                    ColorSchemeType.forestGreen,
                    S.of(context).colorSchemeForestGreen,
                    S.of(context).colorSchemeForestGreenDesc,
                    const Color(0xFF3A6F41),
                  ),
                  const SettingsDivider(),
                  InkWell(
                    onTap: () {
                      ref
                          .read(themeSettingsProvider.notifier)
                          .setColorSchemeType(ColorSchemeType.dynamic);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          // 彩色渐变圆圈
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFFE91E63), // Pink
                                  Color(0xFF9C27B0), // Purple
                                  Color(0xFF2196F3), // Blue
                                  Color(0xFF4CAF50), // Green
                                  Color(0xFFFFEB3B), // Yellow
                                  Color(0xFFFF5722), // Orange
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color:
                                    themeSettings.colorSchemeType ==
                                        ColorSchemeType.dynamic
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                            child:
                                themeSettings.colorSchemeType ==
                                    ColorSchemeType.dynamic
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 16,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  S.of(context).colorSchemeDynamic,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontWeight:
                                            themeSettings.colorSchemeType ==
                                                ColorSchemeType.dynamic
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  S.of(context).colorSchemeDynamicDesc,
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const Radio<ColorSchemeType>(
                            value: ColorSchemeType.dynamic,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // 首页预览卡底框颜色：在线/本地两套，方便一眼区分音源。
          _buildCardFooterColorSection(
            context,
            ref,
            themeSettings,
            localSource: false,
          ),
          const SizedBox(height: 16),
          _buildCardFooterColorSection(
            context,
            ref,
            themeSettings,
            localSource: true,
          ),

          const SizedBox(height: 16),

          SettingsSectionList(
            children: [
              SettingsSwitchTile(
                icon: Icons.blur_on,
                title: S.of(context).liquidGlassNavigation,
                subtitle: S.of(context).liquidGlassNavigationDesc,
                value: useLiquidGlass,
                onChanged: (value) {
                  ref
                      .read(liquidGlassNavigationProvider.notifier)
                      .setEnabled(value);
                },
              ),
              if (useLiquidGlass && !LiquidGlass.isNativePlatform)
                _FallbackGlassTransparencyTile(
                  value: fallbackGlassTransparency,
                  onChanged: ref
                      .read(fallbackGlassTransparencyProvider.notifier)
                      .previewTransparency,
                  onChangeEnd: ref
                      .read(fallbackGlassTransparencyProvider.notifier)
                      .setTransparency,
                ),
            ],
          ),

          const SizedBox(height: 16),

          // 预览卡片
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.of(context).themePreview,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(
                              S.of(context).primaryContainer,
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(
                              S.of(context).secondaryContainer,
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.tertiaryContainer,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(
                              S.of(context).tertiaryContainer,
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onTertiaryContainer,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          height: 60,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Text(
                              S.of(context).surfaceColor,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardFooterColorSection(
    BuildContext context,
    WidgetRef ref,
    ThemeSettings themeSettings, {
    required bool localSource,
  }) {
    final currentColor = CardFooterPalette.resolve(
      context: context,
      settings: themeSettings,
      localSource: localSource,
    ).background;
    final presets = CardFooterPalette.presetOptions(
      Theme.of(context).colorScheme,
      localSource: localSource,
    );
    final selectedPreset = themeSettings.cardFooterPresetFor(
      localSource: localSource,
    );
    final isCustom =
        themeSettings.cardFooterCustomColorFor(localSource: localSource) !=
        null;

    return SettingsSectionCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              localSource
                  ? S.of(context).localCardFooterColor
                  : S.of(context).onlineCardFooterColor,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              localSource
                  ? S.of(context).localCardFooterColorDesc
                  : S.of(context).onlineCardFooterColorDesc,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final preset in presets)
                  _FooterColorSwatch(
                    label: _presetLabel(context, preset.preset),
                    color: preset.color,
                    selected: !isCustom && preset.preset == selectedPreset,
                    onTap: () => ref
                        .read(themeSettingsProvider.notifier)
                        .setCardFooterPreset(
                          localSource: localSource,
                          preset: preset.preset,
                        ),
                  ),
                _FooterColorSwatch(
                  label: S.of(context).cardFooterColorCustom,
                  color: currentColor,
                  selected: isCustom,
                  isCustom: true,
                  onTap: () async {
                    final selected = await _showCardFooterCustomColorDialog(
                      context,
                      currentColor,
                    );
                    if (selected == null || !context.mounted) return;
                    await ref
                        .read(themeSettingsProvider.notifier)
                        .setCardFooterColor(
                          localSource: localSource,
                          color: selected,
                        );
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              S.of(context).cardFooterColorAutoHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _presetLabel(BuildContext context, CardFooterPreset preset) {
    return switch (preset) {
      CardFooterPreset.neutral => S.of(context).cardFooterPresetNeutral,
      CardFooterPreset.primary => S.of(context).cardFooterPresetPrimary,
      CardFooterPreset.secondary => S.of(context).cardFooterPresetSecondary,
      CardFooterPreset.tertiary => S.of(context).cardFooterPresetTertiary,
    };
  }

  Future<Color?> _showCardFooterCustomColorDialog(
    BuildContext context,
    Color initialColor,
  ) async {
    final controller = TextEditingController(text: _colorHex(initialColor));
    String? errorText;
    final result = await showDialog<Color>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final parsed = _parseHexColor(controller.text);
            return AlertDialog(
              title: Text(S.of(context).cardFooterColorCustomTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 7,
                    decoration: InputDecoration(
                      hintText: S.of(context).cardFooterColorHexHint,
                      errorText: errorText,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) {
                      setDialogState(() {
                        errorText = null;
                      });
                    },
                    onSubmitted: (_) {
                      if (parsed != null && context.mounted) {
                        Navigator.of(dialogContext).pop(parsed);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 64,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: parsed ?? initialColor,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        parsed == null
                            ? S.of(context).cardFooterColorInvalidHex
                            : _colorHex(parsed),
                        style: TextStyle(
                          color: CardFooterPalette.foregroundFor(
                            parsed ?? initialColor,
                          ),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(S.of(context).cancel),
                ),
                FilledButton(
                  onPressed: () {
                    final color = _parseHexColor(controller.text);
                    if (color == null) {
                      setDialogState(() {
                        errorText = S.of(context).cardFooterColorInvalidHex;
                      });
                      return;
                    }
                    Navigator.of(dialogContext).pop(color);
                  },
                  child: Text(S.of(context).confirm),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
    return result;
  }

  static String _colorHex(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? _parseHexColor(String text) {
    var value = text.trim();
    if (value.startsWith('#')) value = value.substring(1);
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) return null;
    return Color(0xFF000000 | int.parse(value, radix: 16));
  }

  Widget _buildColorSchemeOption(
    BuildContext context,
    WidgetRef ref,
    ThemeSettings themeSettings,
    ColorSchemeType type,
    String title,
    String subtitle,
    Color previewColor,
  ) {
    final isSelected = themeSettings.colorSchemeType == type;

    return InkWell(
      onTap: () {
        ref.read(themeSettingsProvider.notifier).setColorSchemeType(type);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            // 颜色预览圆圈
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: previewColor,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? Theme.of(context).colorScheme.primary
                      : Colors.transparent,
                  width: 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: previewColor.withValues(alpha: 0.3),
                    blurRadius: 6,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: isSelected
                  ? const Icon(Icons.check, color: Colors.white, size: 16)
                  : null,
            ),
            const SizedBox(width: 12),
            // 标题和副标题
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            // 选中的单选按钮
            Radio<ColorSchemeType>(value: type),
          ],
        ),
      ),
    );
  }
}

class _FooterColorSwatch extends StatelessWidget {
  const _FooterColorSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.isCustom = false,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool isCustom;

  @override
  Widget build(BuildContext context) {
    final foreground = CardFooterPalette.foregroundFor(color);
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 54,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? colorScheme.primary
                        : colorScheme.outline.withValues(alpha: 0.45),
                    width: selected ? 3 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Icon(
                  isCustom
                      ? Icons.palette_outlined
                      : (selected ? Icons.check : null),
                  color: foreground,
                  size: 18,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FallbackGlassTransparencyTile extends StatelessWidget {
  const _FallbackGlassTransparencyTile({
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final percentage = (value * 100).round();
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: Icon(Icons.opacity, color: colorScheme.primary),
      title: Text(S.of(context).fallbackGlassTransparency),
      trailing: SizedBox(
        width: 48,
        child: Text(
          '$percentage%',
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(S.of(context).fallbackGlassTransparencyDesc),
          Slider(
            value: value,
            min: 0,
            max: 1,
            divisions: 20,
            label: '$percentage%',
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }
}
