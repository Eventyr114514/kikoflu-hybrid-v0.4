import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';
import 'log_service.dart';

class StorageService {
  static late Box _settingsBox;
  static late Box _userBox;
  static late Box _cacheBox;
  static late SharedPreferences _prefs;

  static Future<void> init() async {
    // Initialize Hive boxes
    _settingsBox = await Hive.openBox('settings');
    _userBox = await Hive.openBox('users');
    _cacheBox = await Hive.openBox('cache');

    // Initialize SharedPreferences
    _prefs = await SharedPreferences.getInstance();
    await _migrateLegacyPrefs();
  }

  /// 新版 Windows runner 的 ProductName 变了，SharedPreferences 会落到新的
  /// 命名空间。旧版 KikoFlu 的设置（本地库目录、本地源账号、代理等）还在
  /// `%APPDATA%\\com.meteor\\KikoFlu` 下，这里做一次只补缺的迁移。
  static Future<void> _migrateLegacyPrefs() async {
    try {
      final appData = Platform.environment['APPDATA'];
      if (appData == null || appData.isEmpty) return;
      final legacy = File(
        '$appData\\com.meteor\\KikoFlu\\shared_preferences.json',
      );
      if (!legacy.existsSync()) return;
      final raw = jsonDecode(legacy.readAsStringSync());
      if (raw is! Map) return;
      var copied = 0;
      for (final entry in raw.entries) {
        final legacyKey = entry.key.toString();
        if (!legacyKey.startsWith('flutter.')) continue;
        var key = legacyKey.substring('flutter.'.length);
        // 旧文件里还有一层误写的前缀，跳过，避免写入
        // `local_source_force_offline` 的变体。
        if (key.startsWith('flutter.')) continue;
        if (key.isEmpty) continue;
        // setPrefix 会自动补 `flu.v04.`（发布包），因此这里用业务键判断。
        if (_prefs.containsKey(key)) continue;
        final value = entry.value;
        if (value is String) {
          await _prefs.setString(key, value);
        } else if (value is bool) {
          await _prefs.setBool(key, value);
        } else if (value is int) {
          await _prefs.setInt(key, value);
        } else if (value is double) {
          await _prefs.setDouble(key, value);
        } else if (value is List) {
          await _prefs.setStringList(
            key,
            value.map((e) => e.toString()).toList(growable: false),
          );
        } else {
          continue;
        }
        copied++;
      }
      if (copied > 0) {
        LogService.instance.info(
          '已迁移旧版 FLU 偏好 $copied 项',
          tag: 'Storage',
        );
      }
    } catch (e) {
      LogService.instance.warning('迁移旧版 FLU 偏好失败: $e', tag: 'Storage');
    }
  }

  // Settings
  static Future<void> setSetting(String key, dynamic value) async {
    await _settingsBox.put(key, value);
  }

  static T? getSetting<T>(String key, {T? defaultValue}) {
    return _settingsBox.get(key, defaultValue: defaultValue) as T?;
  }

  static Future<void> removeSetting(String key) async {
    await _settingsBox.delete(key);
  }

  // User data
  static Future<void> setUser(String key, dynamic value) async {
    await _userBox.put(key, value);
  }

  static T? getUser<T>(String key, {T? defaultValue}) {
    return _userBox.get(key, defaultValue: defaultValue) as T?;
  }

  static Future<void> removeUser(String key) async {
    await _userBox.delete(key);
  }

  static List<String> getAllUserKeys() {
    return _userBox.keys.cast<String>().toList();
  }

  // Cache
  static Future<void> setCache(String key, dynamic value) async {
    await _cacheBox.put(key, value);
  }

  static T? getCache<T>(String key, {T? defaultValue}) {
    return _cacheBox.get(key, defaultValue: defaultValue) as T?;
  }

  static Future<void> removeCache(String key) async {
    await _cacheBox.delete(key);
  }

  static Future<void> clearCache() async {
    await _cacheBox.clear();
  }

  // SharedPreferences methods
  static Future<void> setString(String key, String value) async {
    await _prefs.setString(key, value);
  }

  static String? getString(String key) {
    return _prefs.getString(key);
  }

  static Future<void> setBool(String key, bool value) async {
    await _prefs.setBool(key, value);
  }

  static bool? getBool(String key) {
    return _prefs.getBool(key);
  }

  static Future<void> setInt(String key, int value) async {
    await _prefs.setInt(key, value);
  }

  static int? getInt(String key) {
    return _prefs.getInt(key);
  }

  static Future<void> remove(String key) async {
    await _prefs.remove(key);
  }

  static Future<void> clear() async {
    await _prefs.clear();
  }

  // Get SharedPreferences instance
  static Future<SharedPreferences> getPrefs() async {
    return _prefs;
  }

  // JSON Map methods for complex objects
  static Future<void> setMap(String key, Map<String, dynamic> value) async {
    await _prefs.setString(key, jsonEncode(value));
  }

  static Map<String, dynamic>? getMap(String key) {
    final jsonString = _prefs.getString(key);
    if (jsonString != null) {
      try {
        return jsonDecode(jsonString) as Map<String, dynamic>;
      } catch (e) {
        logOutput('Error decoding JSON for key $key: $e');
        return null;
      }
    }
    return null;
  }

  /// Returns HTTP headers with server cookie if configured.
  /// Only includes the Cookie header when a non-empty value exists.
  static Map<String, String> get serverCookieHeaders {
    final cookie = getString('server_cookie');
    if (cookie != null && cookie.isNotEmpty) {
      return {'Cookie': cookie};
    }
    return {};
  }
}
