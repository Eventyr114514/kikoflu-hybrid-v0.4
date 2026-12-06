import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/local_source_service.dart';

/// 本地 Kikoeru 数据源实例
final localSourceProvider = Provider<LocalSourceService>((ref) {
  return LocalSourceService.instance;
});

enum LocalSourceState { unknown, online, offline }

/// 本地源可用性：启动时探活，失败尝试拉起一次服务
class LocalSourceStatusNotifier extends StateNotifier<LocalSourceState> {
  LocalSourceStatusNotifier(this._service) : super(LocalSourceState.unknown) {
    unawaited(check());
  }

  final LocalSourceService _service;

  Future<LocalSourceState> check({bool tryStart = false}) async {
    var host = await _service.resolveHost();
    if (host == null && tryStart) {
      await _service.ensureRunning();
      host = await _service.resolveHost();
    }
    final next = host == null ? LocalSourceState.offline : LocalSourceState.online;
    if (mounted) state = next;
    return next;
  }

  Future<bool> ensureOnline() async {
    if (state == LocalSourceState.online) return true;
    final result = await check(tryStart: true);
    return result == LocalSourceState.online;
  }
}

final localSourceStatusProvider =
    StateNotifierProvider<LocalSourceStatusNotifier, LocalSourceState>((ref) {
  return LocalSourceStatusNotifier(ref.watch(localSourceProvider));
});

/// 本地库中已存在的作品 id 集合，用于列表角标与来源判定
class LocalWorkIndexNotifier extends StateNotifier<Set<int>> {
  LocalWorkIndexNotifier() : super(<int>{});

  void replace(Iterable<int> ids) {
    final next = ids.toSet();
    if (next.length == state.length && next.containsAll(state)) return;
    state = next;
  }

  void addAll(Iterable<int> ids) {
    if (ids.isEmpty) return;
    state = {...state, ...ids};
  }
}

final localWorkIndexProvider =
    StateNotifierProvider<LocalWorkIndexNotifier, Set<int>>((ref) {
  return LocalWorkIndexNotifier();
});

/// 当前是否处于「one 站不可达、仅本地库」模式
final offlineModeProvider = StateProvider<bool>((ref) => false);

/// 手动强制「仅本地库」：不请求 one 站，直接把本地库当唯一数据源
class ForceLocalOnlyNotifier extends StateNotifier<bool> {
  ForceLocalOnlyNotifier() : super(false) {
    unawaited(_load());
  }

  static const _prefKey = 'flutter.local_source_force_offline';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) state = prefs.getBool(_prefKey) ?? false;
  }

  Future<void> setEnabled(bool value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, value);
  }

  /// 列表加载前调用：以磁盘上的偏好为准，避免启动时状态尚未异步载入
  Future<bool> isEnabledForLoad() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getBool(_prefKey) ?? false;
    if (mounted && state != value) state = value;
    return value;
  }
}

final forceLocalOnlyProvider =
    StateNotifierProvider<ForceLocalOnlyNotifier, bool>((ref) {
  return ForceLocalOnlyNotifier();
});
