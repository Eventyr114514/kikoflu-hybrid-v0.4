import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 主题模式枚举
enum AppThemeMode {
  system, // 跟随系统
  light, // 浅色模式
  dark, // 深色模式
}

// 颜色方案类型枚举
enum ColorSchemeType {
  oceanBlue, // 海洋蓝（默认）
  forestGreen, // 森林绿
  sunsetOrange, // 日落橙
  lavenderPurple, // 薰衣草紫
  sakuraPink, // 樱花粉
  dynamic, // 系统动态取色
}

/// 预览卡底色的主题预设。
///
/// 预设不是固定色值，而是按当前 ColorScheme 计算出来的：
/// 深色主题统一使用低亮度“墨/炭”家族，浅色主题统一使用高亮度“纸/米”家族。
enum CardFooterPreset { neutral, primary, secondary, tertiary }

// 主题设置状态
class ThemeSettings {
  static const CardFooterPreset defaultOnlineCardFooterPreset =
      CardFooterPreset.primary;
  static const CardFooterPreset defaultLocalCardFooterPreset =
      CardFooterPreset.primary;

  final AppThemeMode themeMode;
  final ColorSchemeType colorSchemeType;
  final CardFooterPreset onlineCardFooterPreset;
  final CardFooterPreset localCardFooterPreset;
  final Color? onlineCardFooterCustomColor;
  final Color? localCardFooterCustomColor;

  const ThemeSettings({
    this.themeMode = AppThemeMode.system,
    this.colorSchemeType = ColorSchemeType.oceanBlue,
    this.onlineCardFooterPreset = defaultOnlineCardFooterPreset,
    this.localCardFooterPreset = defaultLocalCardFooterPreset,
    this.onlineCardFooterCustomColor,
    this.localCardFooterCustomColor,
  });

  ThemeSettings copyWith({
    AppThemeMode? themeMode,
    ColorSchemeType? colorSchemeType,
    CardFooterPreset? onlineCardFooterPreset,
    CardFooterPreset? localCardFooterPreset,
    Color? onlineCardFooterCustomColor,
    Color? localCardFooterCustomColor,
    bool clearOnlineCardFooterCustomColor = false,
    bool clearLocalCardFooterCustomColor = false,
  }) {
    return ThemeSettings(
      themeMode: themeMode ?? this.themeMode,
      colorSchemeType: colorSchemeType ?? this.colorSchemeType,
      onlineCardFooterPreset:
          onlineCardFooterPreset ?? this.onlineCardFooterPreset,
      localCardFooterPreset:
          localCardFooterPreset ?? this.localCardFooterPreset,
      onlineCardFooterCustomColor: clearOnlineCardFooterCustomColor
          ? null
          : (onlineCardFooterCustomColor ?? this.onlineCardFooterCustomColor),
      localCardFooterCustomColor: clearLocalCardFooterCustomColor
          ? null
          : (localCardFooterCustomColor ?? this.localCardFooterCustomColor),
    );
  }

  CardFooterPreset cardFooterPresetFor({required bool localSource}) =>
      localSource ? localCardFooterPreset : onlineCardFooterPreset;

  Color? cardFooterCustomColorFor({required bool localSource}) =>
      localSource ? localCardFooterCustomColor : onlineCardFooterCustomColor;

  ThemeMode toThemeMode() {
    switch (themeMode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
    }
  }
}

// 主题设置控制器
class ThemeSettingsNotifier extends StateNotifier<ThemeSettings> {
  static const String _themeModeKey = 'theme_mode';
  static const String _colorSchemeTypeKey = 'color_scheme_type';
  static const String _onlineCardFooterPresetKey =
      'work_card_footer_online_preset';
  static const String _localCardFooterPresetKey =
      'work_card_footer_local_preset';
  static const String _onlineCardFooterCustomColorKey =
      'work_card_footer_online_custom_color';
  static const String _localCardFooterCustomColorKey =
      'work_card_footer_local_custom_color';
  bool _changedLocally = false;

  ThemeSettingsNotifier() : super(const ThemeSettings()) {
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    final themeModeIndex = prefs.getInt(_themeModeKey) ?? 0;
    final colorSchemeTypeIndex = prefs.getInt(_colorSchemeTypeKey) ?? 0;
    final onlinePresetIndex = prefs.getInt(_onlineCardFooterPresetKey);
    final localPresetIndex = prefs.getInt(_localCardFooterPresetKey);
    final onlineCustomColorValue = prefs.getInt(
      _onlineCardFooterCustomColorKey,
    );
    final localCustomColorValue = prefs.getInt(_localCardFooterCustomColorKey);
    if (!mounted || _changedLocally) return;

    state = ThemeSettings(
      themeMode: AppThemeMode.values[themeModeIndex],
      colorSchemeType: ColorSchemeType.values[colorSchemeTypeIndex],
      onlineCardFooterPreset: _presetFromIndex(
        onlinePresetIndex,
        ThemeSettings.defaultOnlineCardFooterPreset,
      ),
      localCardFooterPreset: _presetFromIndex(
        localPresetIndex,
        ThemeSettings.defaultLocalCardFooterPreset,
      ),
      onlineCardFooterCustomColor: onlineCustomColorValue != null
          ? Color(onlineCustomColorValue)
          : null,
      localCardFooterCustomColor: localCustomColorValue != null
          ? Color(localCustomColorValue)
          : null,
    );
  }

  static CardFooterPreset _presetFromIndex(
    int? index,
    CardFooterPreset fallback,
  ) {
    if (index == null || index < 0 || index >= CardFooterPreset.values.length) {
      return fallback;
    }
    return CardFooterPreset.values[index];
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    _changedLocally = true;
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeModeKey, mode.index);
  }

  Future<void> setColorSchemeType(ColorSchemeType type) async {
    _changedLocally = true;
    state = state.copyWith(colorSchemeType: type);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_colorSchemeTypeKey, type.index);
  }

  Future<void> setCardFooterPreset({
    required bool localSource,
    required CardFooterPreset preset,
  }) async {
    _changedLocally = true;
    state = state.copyWith(
      onlineCardFooterPreset: localSource ? null : preset,
      localCardFooterPreset: localSource ? preset : null,
      clearOnlineCardFooterCustomColor: !localSource,
      clearLocalCardFooterCustomColor: localSource,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      localSource ? _localCardFooterPresetKey : _onlineCardFooterPresetKey,
      preset.index,
    );
    await prefs.remove(
      localSource
          ? _localCardFooterCustomColorKey
          : _onlineCardFooterCustomColorKey,
    );
  }

  Future<void> setCardFooterColor({
    required bool localSource,
    required Color color,
  }) async {
    _changedLocally = true;
    state = state.copyWith(
      onlineCardFooterCustomColor: localSource ? null : color,
      localCardFooterCustomColor: localSource ? color : null,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      localSource
          ? _localCardFooterCustomColorKey
          : _onlineCardFooterCustomColorKey,
      color.toARGB32(),
    );
  }

  Future<void> resetToDefault() async {
    _changedLocally = true;
    state = const ThemeSettings();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeModeKey, AppThemeMode.system.index);
    await prefs.setInt(_colorSchemeTypeKey, ColorSchemeType.oceanBlue.index);
    await prefs.remove(_onlineCardFooterPresetKey);
    await prefs.remove(_localCardFooterPresetKey);
    await prefs.remove(_onlineCardFooterCustomColorKey);
    await prefs.remove(_localCardFooterCustomColorKey);
  }
}

// 主题设置提供者
final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, ThemeSettings>((ref) {
      return ThemeSettingsNotifier();
    });
