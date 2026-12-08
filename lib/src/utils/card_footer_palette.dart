import 'package:flutter/material.dart';

import '../providers/theme_provider.dart';

/// 预览卡信息区的自适应配色。
///
/// 原则：
/// - 底色始终保留用户/主题选定的颜色；
/// - 标题、正文、标签文字在纯黑/纯白之间选择对比度更高的一个；
/// - 标签不依赖“底色和地基色不同”来区分，而是统一加前景色边框；
/// - 价格和星级保留红/黄语义，但按底色深浅切换色阶。
class CardFooterPalette {
  const CardFooterPalette({
    required this.background,
    required this.foreground,
    required this.secondaryForeground,
    required this.border,
    required this.chipBackground,
    required this.chipBorder,
    required this.priceColor,
    required this.starColor,
    required this.infoColor,
  });

  final Color background;
  final Color foreground;
  final Color secondaryForeground;
  final Color border;
  final Color chipBackground;
  final Color chipBorder;
  final Color priceColor;
  final Color starColor;
  final Color infoColor;

  MetadataChipStyle get chipStyle => MetadataChipStyle(
    background: chipBackground,
    foreground: foreground,
    border: chipBorder,
  );

  static CardFooterPalette resolve({
    required BuildContext context,
    required ThemeSettings settings,
    required bool localSource,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final presets = presetOptions(colorScheme, localSource: localSource);
    final customColor = settings.cardFooterCustomColorFor(
      localSource: localSource,
    );
    final selectedPreset = settings.cardFooterPresetFor(
      localSource: localSource,
    );
    final background =
        customColor ??
        presets
            .firstWhere(
              (option) => option.preset == selectedPreset,
              orElse: () => presets.first,
            )
            .color;

    final foreground = foregroundFor(background);
    final secondary = _secondaryForeground(background, foreground);
    final isDark = background.computeLuminance() < 0.42;

    return CardFooterPalette(
      background: background,
      foreground: foreground,
      secondaryForeground: secondary,
      border: foreground.withValues(alpha: 0.24),
      chipBackground: Color.alphaBlend(
        foreground.withValues(alpha: 0.08),
        background,
      ),
      chipBorder: foreground.withValues(alpha: 0.30),
      priceColor: _bestAccent(
        background,
        isDark
            ? const [Color(0xFFFFB4AB), Color(0xFFFFDAD6)]
            : const [Color(0xFFB3261E), Color(0xFF8C1D18)],
        fallback: foreground,
        minContrast: 4.5,
      ),
      starColor: _bestAccent(
        background,
        isDark
            ? const [Color(0xFFFFD54F), Color(0xFFFFE082)]
            : const [Color(0xFF8A5A00), Color(0xFF6D4C00)],
        fallback: foreground,
        minContrast: 3.0,
      ),
      infoColor: _bestAccent(
        background,
        isDark
            ? const [Color(0xFF90CAF9), Color(0xFF64B5F6)]
            : const [Color(0xFF1565C0), Color(0xFF0D47A1)],
        fallback: foreground,
        minContrast: 4.5,
      ),
    );
  }

  /// 主题自动预设色。
  ///
  /// 在线卡保持基准：深色近黑，浅色近白。
  /// 本地卡用灰阶偏移区分：深色主题把本地底色提亮成深灰，形成黑/灰对比；
  /// 浅色主题把本地底色压暗成暖浅灰，形成白/浅灰对比。
  /// 两者再叠加少量主题色相，避免卡片完全无彩色。
  static List<CardFooterPresetColor> presetOptions(
    ColorScheme colorScheme, {
    required bool localSource,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final base = localSource
        ? (isDark ? const Color(0xFF3A4145) : const Color(0xFFE2D7CC))
        : (isDark ? const Color(0xFF101619) : const Color(0xFFF2F7F8));

    // 深色卡片使用 container 色（本身就是低亮度），浅色卡片使用 primary 等
    // 深色色相做轻微染色；这样无论当前主题色多亮，卡片都不会脱离暗/亮区间。
    final accentPrimary = isDark
        ? colorScheme.primaryContainer
        : colorScheme.primary;
    final accentSecondary = isDark
        ? colorScheme.secondaryContainer
        : colorScheme.secondary;
    final accentTertiary = isDark
        ? colorScheme.tertiaryContainer
        : colorScheme.tertiary;

    // 本地卡只用更轻的染色，保留灰阶观感；在线卡继续使用原来的染色强度。
    final strengths = localSource
        ? (primary: 0.10, secondary: 0.09, tertiary: 0.10)
        : (primary: 0.24, secondary: 0.20, tertiary: 0.22);

    return [
      CardFooterPresetColor(preset: CardFooterPreset.neutral, color: base),
      CardFooterPresetColor(
        preset: CardFooterPreset.primary,
        color: _blend(base, accentPrimary, strengths.primary),
      ),
      CardFooterPresetColor(
        preset: CardFooterPreset.secondary,
        color: _blend(base, accentSecondary, strengths.secondary),
      ),
      CardFooterPresetColor(
        preset: CardFooterPreset.tertiary,
        color: _blend(base, accentTertiary, strengths.tertiary),
      ),
    ];
  }

  static Color foregroundFor(Color background) {
    final blackContrast = contrastRatio(Colors.black, background);
    final whiteContrast = contrastRatio(Colors.white, background);
    return blackContrast >= whiteContrast ? Colors.black : Colors.white;
  }

  static double contrastRatio(Color foreground, Color background) {
    final fg = foreground.computeLuminance();
    final bg = background.computeLuminance();
    final lighter = fg > bg ? fg : bg;
    final darker = fg > bg ? bg : fg;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _secondaryForeground(Color background, Color foreground) {
    final candidate = Color.alphaBlend(
      foreground.withValues(alpha: 0.82),
      background,
    );
    if (contrastRatio(candidate, background) >= 4.5) return candidate;
    return foreground;
  }

  static Color _bestAccent(
    Color background,
    List<Color> candidates, {
    required Color fallback,
    required double minContrast,
  }) {
    for (final candidate in candidates) {
      if (contrastRatio(candidate, background) >= minContrast) {
        return candidate;
      }
    }
    return fallback;
  }

  static Color _blend(Color base, Color accent, double amount) {
    return Color.alphaBlend(accent.withValues(alpha: amount), base);
  }
}

class CardFooterPresetColor {
  const CardFooterPresetColor({required this.preset, required this.color});

  final CardFooterPreset preset;
  final Color color;
}

/// 作品来源的固定语义色。
///
/// 字幕标签不跟随卡片底色变化，避免深/浅主题下绿、红失去辨识度；
/// 在线统一绿色，本地统一红色，和封面上的“本地音源”角标形成呼应。
abstract final class WorkSourceBadgeColors {
  static const Color onlineSubtitle = Color(0xFF2E7D32);
  static const Color localSubtitle = Color(0xFFC62828);

  static Color subtitle({required bool isLocal}) =>
      isLocal ? localSubtitle : onlineSubtitle;
}

class MetadataChipStyle {
  const MetadataChipStyle({
    required this.background,
    required this.foreground,
    required this.border,
  });

  final Color background;
  final Color foreground;
  final Color border;
}
