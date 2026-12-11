import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一条更新通道（原作者仓库 / 本作仓库）。
class UpdateChannel {
  const UpdateChannel({
    required this.name,
    required this.apiUrl,
    required this.releaseUrl,
    required this.compareAgainst,
    this.enabled = true,
  });

  final String name;
  final String apiUrl;
  final String releaseUrl;

  /// 用哪个版本号去比：原作者通道比「基于的原版号」，本作通道比自己的版本号。
  final String Function() compareAgainst;
  final bool enabled;
}

/// 更新检测。
///
/// 本作发布版只检查自己的仓库；原作者通道保留为禁用状态，
/// 避免把上游版本误当成 FluH 的更新。
class UpdateService {
  /// 本版基于的上游版本。
  static const String baseProjectVersion = '3.8.2';

  static const String _originalApi =
      'https://api.github.com/repos/pa-jesusf/KikoFlu/releases/latest';
  static const String _originalRelease =
      'https://github.com/pa-jesusf/KikoFlu/releases/latest';

  /// 本作仓库。仓库名沿用 V0.4 以保持旧链接可用，Release 内容到 V0.5.1。
  static const String _myRepoApi =
      'https://api.github.com/repos/Eventyr114514/kikoflu-hybrid-v0.4/releases/latest';
  static const String _myRepoRelease =
      'https://github.com/Eventyr114514/kikoflu-hybrid-v0.4/releases/latest';

  static const String _keyLastCheckedVersion = 'last_checked_version';
  static const String _keyLastNotifiedVersion = 'last_notified_version';
  static const String _keyLastCheckTime = 'last_check_time';

  final Dio _dio;

  UpdateService({Dio? dio}) : _dio = dio ?? Dio();

  Future<List<UpdateChannel>> _channels() async {
    final packageInfo = await PackageInfo.fromPlatform();
    return [
      if (_myRepoApi.isNotEmpty)
        UpdateChannel(
          name: '本作',
          apiUrl: _myRepoApi,
          releaseUrl: _myRepoRelease,
          compareAgainst: () => packageInfo.version,
        ),
      // 保留原作者通道的定义，但发布版不拿上游版本提示本作更新。
      UpdateChannel(
        name: '原作者',
        apiUrl: _originalApi,
        releaseUrl: _originalRelease,
        compareAgainst: () => baseProjectVersion,
        enabled: false,
      ),
    ];
  }

  /// 依次查所有启用的通道，返回第一个「确实有新版本」的结果。
  Future<UpdateInfo?> checkForUpdates({bool force = false}) async {
    try {
      final currentVersion = (await PackageInfo.fromPlatform()).version;

      if (!force) {
        final prefs = await SharedPreferences.getInstance();
        final lastCheckTime = prefs.getInt(_keyLastCheckTime) ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - lastCheckTime < 3600000) {
          return null;
        }
      }

      for (final channel in await _channels()) {
        if (!channel.enabled) continue;
        final info = await _checkChannel(channel, currentVersion);
        if (info != null && info.hasNewVersion) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_keyLastCheckedVersion, info.latestVersion);
          await prefs.setInt(
            _keyLastCheckTime,
            DateTime.now().millisecondsSinceEpoch,
          );
          return info;
        }
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _keyLastCheckTime,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // 静默失败：检查更新不影响主流程
    }
    return null;
  }

  Future<UpdateInfo?> _checkChannel(
    UpdateChannel channel,
    String currentVersion,
  ) async {
    final response = await _dio.get(
      channel.apiUrl,
      options: Options(
        headers: {'Accept': 'application/vnd.github.v3+json'},
        receiveTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
      ),
    );
    if (response.statusCode != 200) return null;
    final data = response.data;
    final tagName = data is Map ? (data['tag_name'] as String? ?? '') : '';
    final latest = tagName
        .replaceFirst('v', '')
        .replaceFirst(RegExp(r'\(.*\)'), '')
        .trim();
    if (latest.isEmpty) return null;
    final baseline = channel.compareAgainst();
    return UpdateInfo(
      latestVersion: latest,
      currentVersion: baseline,
      releaseUrl: channel.releaseUrl,
      hasNewVersion: _compareVersions(baseline, latest) < 0,
      source: channel.name,
    );
  }

  /// 首页红点暂时不用：双通道版本号体系不同，弹窗只在「关于」页里出现。
  Future<bool> shouldShowRedDot() async => false;

  Future<void> markAsNotified() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastCheckedVersion = prefs.getString(_keyLastCheckedVersion);
      if (lastCheckedVersion != null) {
        await prefs.setString(_keyLastNotifiedVersion, lastCheckedVersion);
      }
    } catch (_) {}
  }

  int _compareVersions(String v1, String v2) {
    final parts1 = v1.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final parts2 = v2.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final maxLength = parts1.length > parts2.length
        ? parts1.length
        : parts2.length;
    for (var i = 0; i < maxLength; i++) {
      final p1 = i < parts1.length ? parts1[i] : 0;
      final p2 = i < parts2.length ? parts2[i] : 0;
      if (p1 < p2) return -1;
      if (p1 > p2) return 1;
    }
    return 0;
  }

  Future<void> clearUpdateData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyLastCheckedVersion);
      await prefs.remove(_keyLastNotifiedVersion);
      await prefs.remove(_keyLastCheckTime);
    } catch (_) {}
  }
}

/// 可用的更新信息。
class UpdateInfo {
  final String latestVersion;
  final String currentVersion;
  final String releaseUrl;
  final bool hasNewVersion;

  /// 哪个通道报的：原作者 / 本作
  final String source;

  const UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.releaseUrl,
    required this.hasNewVersion,
    this.source = '',
  });

  @override
  String toString() =>
      'UpdateInfo($source latest: $latestVersion, current: $currentVersion, hasNew: $hasNewVersion)';
}
