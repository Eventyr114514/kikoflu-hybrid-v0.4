import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/audio_duration_probe.dart';
import '../utils/file_tree_utils.dart';
import 'log_service.dart';
import 'storage_service.dart';

final _log = LogService.instance;

/// 本地音声库匹配：用"番号定位作品目录 + 云端轨道时长反查本地文件"。
///
/// 库结构约定（用户人工整理的库）：
///   <库根>/mp3|flac|other/RJ01002223 中文标题/01.中文曲名.mp3
/// 目录名里带 RJ 号，作品目录内是扁平的音频文件 + 同名 .lrc + 图片。
///
/// 匹配方向是"云端这一轨 -> 本地哪个文件"，因此不需要在云端挑 SE 版本；
/// 本地通常只保留含 SE 的那一套，命中即可。
class LocalLibraryService {
  LocalLibraryService._();

  /// 库根目录设置键（存 SharedPreferences）。
  static const String rootKey = 'local_library_root';

  /// 多目录设置键（JSON 数组）；为空时回退到 [rootKey]。
  static const String rootsKey = 'local_library_roots';

  /// 老版本约定的分类目录名。现在只作为「顺便扫到」的兼容路径，
  /// 不再要求用户必须这样分层。
  static const List<String> categoryDirs = ['mp3', 'flac', 'other'];

  /// 发布包默认库目录只初始化一次；用户清空后不再强行塞回来。
  static const String defaultSeededKey = 'local_library_default_seeded';

  static const double defaultToleranceSeconds = 1.0;

  static final RegExp _rjPattern = RegExp(r'RJ(\d{5,8})', caseSensitive: false);

  static const Set<String> _audioExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.m4a',
    '.ogg',
    '.aac',
    '.wma',
  };

  static Map<String, List<String>>? _workDirIndex;
  static String? _indexBuiltForRoot;
  static bool _warnedMissingRoot = false;
  static final Map<String, double?> _durationCache = {};
  static final Map<String, List<MapEntry<String, double>>> _candidatesByCode = {};

  static String? get rootPath {
    final roots = rootPaths;
    return roots.isEmpty ? null : roots.first;
  }

  /// 当前配置的所有库根（可多个；末尾的目录不覆盖前面的索引）。
  static List<String> get rootPaths {
    final raw = StorageService.getString(rootsKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final list = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (list.isNotEmpty) return list;
        }
      } catch (_) {}
    }
    final single = StorageService.getString(rootKey);
    if (single == null || single.trim().isEmpty) return const [];
    return [single.trim()];
  }

  static bool get isConfigured => rootPaths.isNotEmpty;

  /// 发布包内的空库目录：`<程序目录>\library`。
  static String? get defaultRootPath {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      return p.join(exeDir.path, 'library');
    } catch (_) {
      return null;
    }
  }

  /// 全新安装时把包内 `library` 设为「当前目录」的默认值。
  ///
  /// 只做一次：老用户已有目录时不覆盖；用户以后主动清空也不会再塞回来。
  static Future<void> ensureDefaultRoot() async {
    if (StorageService.getString(defaultSeededKey) == 'true') return;
    if (rootPaths.isNotEmpty) {
      await StorageService.setString(defaultSeededKey, 'true');
      return;
    }
    final path = defaultRootPath;
    if (path == null || path.isEmpty) return;
    try {
      final dir = Directory(path);
      if (!await dir.exists()) await dir.create(recursive: true);
      await setRootPaths([path]);
      await StorageService.setString(defaultSeededKey, 'true');
      _log.info('本地音声库默认目录: $path', tag: 'LocalLibrary');
    } catch (e) {
      _log.error('创建默认本地库目录失败: $e', tag: 'LocalLibrary');
    }
  }

  /// 覆盖式保存多目录（同时清掉旧的单目录键，避免两处不一致）。
  static Future<void> setRootPaths(List<String> paths) async {
    final cleaned = <String>[];
    for (final path in paths) {
      final value = path.trim();
      if (value.isEmpty) continue;
      if (!cleaned.contains(value)) cleaned.add(value);
    }
    await StorageService.setString(rootsKey, jsonEncode(cleaned));
    if (cleaned.isNotEmpty) {
      await StorageService.setString(rootKey, cleaned.first);
    } else {
      await StorageService.remove(rootKey);
    }
    invalidateCache();
  }

  /// 落盘诊断日志（便于线上验证本地命中情况）。
  ///
  /// 写入串行化，避免多轨并发命中时两行日志互相穿插。
  static Future<void> _logChain = Future<void>.value();

  static void _fileLog(String msg) {
    final line = '${DateTime.now().toIso8601String()} $msg\n';
    _logChain = _logChain.then((_) async {
      try {
        final base = Platform.environment['USERPROFILE'];
        if (base == null || base.isEmpty) return;
        final dir = Directory(p.join(base, 'Documents', 'KikoFlu'));
        if (!await dir.exists()) await dir.create(recursive: true);
        await File(p.join(dir.path, 'local_library.log')).writeAsString(
          line,
          mode: FileMode.append,
          flush: true,
        );
      } catch (_) {}
    });
  }

  static Future<void> setRootPath(String path) async {
    await setRootPaths([path]);
    _log.info('本地音声库目录已设为: $path', tag: 'LocalLibrary');
  }

  static Future<void> clearRootPath() async {
    await StorageService.remove(rootKey);
    await StorageService.remove(rootsKey);
    invalidateCache();
  }

  static void invalidateCache() {
    _workDirIndex = null;
    _indexBuiltForRoot = null;
    _durationCache.clear();
    _candidatesByCode.clear();
  }

  /// 归一化番号：RJ + 至少 8 位数字（补齐左侧 0）。
  static String normalizeWorkCode(String code) {
    final digits = code.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return code.toUpperCase();
    final padded = digits.length >= 8 ? digits : digits.padLeft(8, '0');
    return 'RJ$padded';
  }

  /// 从云端文件节点推断 RJ 号。
  ///
  /// 依次尝试：节点自带 work.source_id -> 媒体 URL 里的 /RJxxxxxx/ -> 标题。
  static String? extractWorkCode(dynamic file) {
    final workNode = FileTreeUtils.property(file, 'work');
    final sourceId = FileTreeUtils.property(workNode, 'source_id') ??
        FileTreeUtils.property(file, 'source_id') ??
        FileTreeUtils.property(file, 'sourceId');
    if (sourceId != null) {
      final m = _rjPattern.firstMatch(sourceId.toString());
      if (m != null) return normalizeWorkCode('RJ${m.group(1)}');
    }

    for (final key in const [
      'mediaStreamUrl',
      'mediaDownloadUrl',
      'streamLowQualityUrl',
    ]) {
      final url = FileTreeUtils.property(file, key)?.toString();
      if (url == null || url.isEmpty) continue;
      final m = _rjPattern.firstMatch(url);
      if (m != null) return normalizeWorkCode('RJ${m.group(1)}');
    }

    return null;
  }

  /// 云端节点时长（秒）。
  static double? extractDurationSeconds(dynamic file) {
    final raw = FileTreeUtils.property(file, 'duration');
    if (raw is num) {
      return raw > 0 ? raw.toDouble() : null;
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      return (parsed != null && parsed > 0) ? parsed : null;
    }
    return null;
  }

  static Future<Map<String, List<String>>> _ensureIndex(
    List<String> roots,
  ) async {
    final cacheKey = roots.join('|');
    final cached = _workDirIndex;
    if (cached != null && _indexBuiltForRoot == cacheKey) return cached;

    final sw = Stopwatch()..start();
    // RJ -> (目录, 修改时间)。目录可分布在多个根里。
    final found = <String, List<MapEntry<String, DateTime>>>{};

    for (final root in roots) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (entity is! Directory) continue;
          final depth = p.split(p.relative(entity.path, from: root)).length;
          if (depth > 4) continue;
          final name = p.basename(entity.path);
          final m = _rjPattern.firstMatch(name);
          if (m == null) continue;
          final key = normalizeWorkCode('RJ${m.group(1)}');
          final stat = await entity.stat();
          (found[key] ??= <MapEntry<String, DateTime>>[])
              .add(MapEntry(entity.path, stat.modified));
        }
      } catch (e) {
        _log.error('扫描本地库目录失败: $root, $e', tag: 'LocalLibrary');
      }
    }

    final index = <String, List<String>>{};
    var dropped = 0;
    found.forEach((code, entries) {
      // 同一番号出现在多个目录：保留修改时间最新的那个，过滤掉最早的副本。
      entries.sort((a, b) => b.value.compareTo(a.value));
      index[code] = [entries.first.key];
      if (entries.length > 1) dropped += entries.length - 1;
    });

    _workDirIndex = index;
    _indexBuiltForRoot = cacheKey;
    _log.info(
      '本地库索引完成: ${index.length} 个番号, 耗时 ${sw.elapsedMilliseconds}ms',
      tag: 'LocalLibrary',
    );
    _fileLog(
      '索引完成: ${index.length} 个番号 (${sw.elapsedMilliseconds}ms) '
      'roots=${roots.length} 去重丢弃=$dropped',
    );
    return index;
  }

  static Future<double?> _durationOf(String path) async {
    if (_durationCache.containsKey(path)) return _durationCache[path];
    final value = await AudioDurationProbe.probe(path);
    _durationCache[path] = value;
    return value;
  }

  static Future<List<MapEntry<String, double>>> _localAudiosWithDuration(
    List<String> workDirs,
  ) async {
    final results = <MapEntry<String, double>>[];
    for (final dirPath in workDirs) {
      final dir = Directory(dirPath);
      if (!await dir.exists()) continue;
      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final lower = entity.path.toLowerCase();
          final ext = p.extension(lower);
          if (!_audioExtensions.contains(ext)) continue;
          final duration = await _durationOf(entity.path);
          if (duration == null || duration <= 0) continue;
          results.add(MapEntry(entity.path, duration));
        }
      } catch (e) {
        _log.error('读取作品目录失败: $dirPath, $e', tag: 'LocalLibrary');
      }
    }
    return results;
  }

  /// 云端轨道 -> 本地音频文件。
  ///
  /// 命中条件：同一番号作品目录内，存在时长差 <= [toleranceSeconds] 的音频；
  /// 多个候选时按"时长最接近 + 格式偏好"择优。
  static Future<String?> matchCloudTrack(
    dynamic file, {
    double toleranceSeconds = defaultToleranceSeconds,
    String? rootOverride,
  }) async {
    final roots =
        rootOverride != null ? <String>[rootOverride] : rootPaths;
    if (roots.isEmpty) {
      if (!_warnedMissingRoot) {
        _warnedMissingRoot = true;
        _fileLog('未配置本地库根目录，跳过本地匹配');
      }
      return null;
    }

    final code = extractWorkCode(file);
    if (code == null) return null;

    final cloudDuration = extractDurationSeconds(file);
    if (cloudDuration == null) return null;

    final index = await _ensureIndex(roots);
    final workDirs = index[code];
    if (workDirs == null || workDirs.isEmpty) return null;

    final title = FileTreeUtils.titleOf(file).toLowerCase();
    final cloudExt = p.extension(title);

    var candidates = _candidatesByCode[code];
    if (candidates == null) {
      candidates = await _localAudiosWithDuration(workDirs);
      _candidatesByCode[code] = candidates;
    }
    if (candidates.isEmpty) return null;

    MapEntry<String, double>? best;
    var bestScore = double.infinity;

    for (final candidate in candidates) {
      final diff = (candidate.value - cloudDuration).abs();
      if (diff > toleranceSeconds) continue;

      final localExt = p.extension(candidate.key.toLowerCase());
      var score = diff;
      if (cloudExt == '.mp3' && localExt != '.mp3') {
        score += 0.2;
      } else if (cloudExt == '.wav' && localExt != '.flac' && localExt != '.wav') {
        score += 0.2;
      }

      if (score < bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    if (best == null) return null;

    final hitMsg =
        '本地命中 $code: ${p.basename(best.key)} '
        '(本地 ${best.value.toStringAsFixed(1)}s / 云端 ${cloudDuration.toStringAsFixed(1)}s)';
    _log.debug(hitMsg, tag: 'LocalLibrary');
    _fileLog(hitMsg);
    return best.key;
  }

  /// 统计用：某番号在本地是否已收录（只查索引，不读音频）。
  static Future<bool> hasWork(String code, {String? rootOverride}) async {
    final roots =
        rootOverride != null ? <String>[rootOverride] : rootPaths;
    if (roots.isEmpty) return false;
    final index = await _ensureIndex(roots);
    return index.containsKey(normalizeWorkCode(code));
  }

  /// 当前索引的「番号 → 作品目录」快照（本地封面扫描用）。
  static Future<Map<String, String>> workDirSnapshot({
    List<String>? roots,
  }) async {
    final list = roots ?? rootPaths;
    if (list.isEmpty) return const {};
    final index = await _ensureIndex(list);
    return {
      for (final entry in index.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value.first,
    };
  }

  /// 已索引的番号数量（设置页"重新扫描"用）。
  static Future<int> indexedWorkCount({
    bool forceRebuild = false,
    String? rootOverride,
  }) async {
    final roots =
        rootOverride != null ? <String>[rootOverride] : rootPaths;
    if (roots.isEmpty) return 0;
    if (forceRebuild) invalidateCache();
    final index = await _ensureIndex(roots);
    return index.length;
  }
}
