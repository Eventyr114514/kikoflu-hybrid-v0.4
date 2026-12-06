import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_paths.dart';
import 'diag_log.dart';
import 'local_library_service.dart';
import 'storage_service.dart';

/// 一次本地封面扫描的结果。
class LocalCoverResult {
  const LocalCoverResult({
    this.applied = 0,
    this.skippedExisting = 0,
    this.notFound = 0,
    this.appliedCodes = const [],
  });

  final int applied;
  final int skippedExisting;
  final int notFound;
  final List<String> appliedCodes;

  int get total => applied + skippedExisting + notFound;
}

class LocalCoverPick {
  const LocalCoverPick({
    required this.code,
    required this.path,
    required this.score,
    required this.reason,
  });

  final String code;
  final String path;
  final double score;
  final String reason;
}

/// 用作品文件夹里的图片给 Kikoeru 补封面。
///
/// 原理：Kikoeru 的 `/api/cover/{id}` 直接读 `covers\<RJ>_img_main.jpg`，
/// 所以只要在扫描入库前把选中的本地图写到这个文件名，全客户端（网格、
/// 详情、播放器、手机端）都会用它，不需要改所有封面加载点。
///
/// 选择规则：文件名关键词 > 分辨率 > 比例 > 层级；特典/关系图/剧情介绍
/// 这类图会被明显压低分，分不够就放弃，交给 DL 封面兜底。
class LocalCoverService {
  LocalCoverService._();

  static const String _enabledKey = 'local_cover_enabled';

  static const _coverHints = [
    'cover',
    '表紙',
    '表纸',
    'ジャケット',
    'パッケージ',
    'package',
    '高画質',
    '高画质',
    '封面',
    'jacket',
  ];

  static const _antiHints = [
    '特典',
    'おまけ',
    'omake',
    'sample',
    'サンプル',
    '関係図',
    '关系图',
    'あらすじ',
    'ストーリー',
    'story',
    '紹介',
    '漫画',
    'イラスト',
    'chara',
    'キャラ',
    'ロゴ',
    'logo',
    '座談会',
    '台本',
    'script',
  ];

  static bool get enabled => StorageService.getBool(_enabledKey) ?? true;

  static Future<void> setEnabled(bool value) =>
      StorageService.setBool(_enabledKey, value);

  /// 对一批根目录执行：本地有合格图就写成本地封面。
  ///
  /// [overwrite] 为 false 时只补没有封面的作品；为 true 时，
  /// 本地候选合格就覆盖已有封面（包括 Kikoeru 已经抓下来的 DL 封面）。
  /// [onlyCodes] 只处理指定番号，启动扫描后的“新增作品”走这个入口，
  /// 避免每次启动把所有旧作品重新扫一遍。
  static Future<LocalCoverResult> applyForRoots(
    List<String> roots, {
    bool overwrite = false,
    Set<String>? onlyCodes,
  }) async {
    if (roots.isEmpty) return const LocalCoverResult();
    final covers = _coversDir();
    if (covers == null) {
      DiagLog.add('[cover] 找不到 Kikoeru\covers');
      return const LocalCoverResult();
    }

    final works = await LocalLibraryService.workDirSnapshot(roots: roots);
    var applied = 0;
    var skipped = 0;
    var notFound = 0;
    final codes = <String>[];

    for (final entry in works.entries) {
      final code = entry.key;
      if (onlyCodes != null && !onlyCodes.contains(code)) continue;
      final target = File(p.join(covers.path, '${code}_img_main.jpg'));
      if (!overwrite && await target.exists()) {
        await _ensureThumbs(covers, code, target);
        skipped++;
        continue;
      }
      final pick = await _pick(entry.value, code);
      if (pick == null) {
        notFound++;
        continue;
      }
      try {
        await File(pick.path).copy(target.path);
        await _ensureThumbs(covers, code, target, force: overwrite);
        applied++;
        codes.add(code);
        DiagLog.add('[cover] $code <- ${pick.path} (${pick.score.toStringAsFixed(0)})');
      } catch (e) {
        notFound++;
        DiagLog.add('[cover] $code 复制失败: $e');
      }
    }

    DiagLog.add(
      '[cover] 完成 applied=$applied skipped=$skipped notFound=$notFound '
      'overwrite=$overwrite onlyCodes=${onlyCodes?.length ?? '-'} roots=${roots.length}',
    );
    return LocalCoverResult(
      applied: applied,
      skippedExisting: skipped,
      notFound: notFound,
      appliedCodes: codes,
    );
  }

  /// 顺手补 Kikoeru 的两张小图；失败不影响主封面。
  /// [force] 为 true 时连旧缩略图一起重做（主图被本地图替换时必须重做）。
  static Future<void> _ensureThumbs(
    Directory covers,
    String code,
    File main, {
    bool force = false,
  }) async {
    final kiko = AppPaths.kikoeruDir();
    if (kiko == null) return;
    final ffmpeg = File(p.join(kiko.path, 'ffmpeg.exe'));
    if (!await ffmpeg.exists()) return;

    Future<void> build(String suffix, int width) async {
      final out = File(p.join(covers.path, '${code}_img_$suffix.jpg'));
      if (!force && await out.exists()) return;
      try {
        await Process.run(
          ffmpeg.path,
          [
            '-y',
            '-loglevel',
            'error',
            '-i',
            main.path,
            '-vf',
            'scale=$width:-2',
            out.path,
          ],
        ).timeout(const Duration(seconds: 20));
      } catch (_) {}
    }

    await build('240x240', 240);
    await build('sam', 100);
  }

  /// 扫描单个作品目录，返回置信度最高的一张图；不够自信返回 null。
  static Future<LocalCoverPick?> _pick(String dirPath, String code) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return null;

    final candidates = <File>[];
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final rel = p.relative(entity.path, from: dirPath);
        if (p.split(rel).length > 4) continue;
        final ext = p.extension(rel).toLowerCase();
        if (!const {'.jpg', '.jpeg', '.png', '.webp', '.bmp'}.contains(ext)) {
          continue;
        }
        final stat = await entity.stat();
        if (stat.size < 8 * 1024) continue;
        candidates.add(entity);
      }
    } catch (_) {
      return null;
    }
    if (candidates.isEmpty) return null;

    final scored = <MapEntry<File, (double, String)>>[];
    for (final file in candidates) {
      final rel = p.relative(file.path, from: dirPath);
      final lower = rel.toLowerCase();
      final name = p.basenameWithoutExtension(lower);
      final parent = p.dirname(lower);

      var score = 0.0;
      final reasons = <String>[];
      for (final hint in _coverHints) {
        if (name.contains(hint)) {
          score += 120;
          reasons.add('名含$hint');
          break;
        }
      }
      var anti = 0;
      for (final hint in _antiHints) {
        if (lower.contains(hint)) {
          anti++;
          reasons.add('含$hint');
          if (anti >= 2) break;
        }
      }
      score -= anti * 90;
      if (parent.contains('特典') || parent.contains('おまけ')) score -= 60;

      final depth = p.split(rel).length - 1;
      score -= depth * 8;
      score += (await file.length() / (1024 * 1024)) * 2 > 20
          ? 20
          : (await file.length() / (1024 * 1024)) * 2;

      final size = await _imageSize(file);
      if (size != null) {
        final w = size.$1;
        final h = size.$2;
        if (w >= 600 && h >= 600) score += 25;
        if (w < 300 || h < 300) score -= 60;
        final area = w * h;
        if (area > 1000000) score += 15;
        if (h > 0) {
          final ratio = w / h;
          if (ratio >= 0.65 && ratio <= 1.05) score += 10;
          if (ratio > 1.4) score -= 15;
        }
      } else {
        score -= 10;
      }

      scored.add(MapEntry(file, (score, reasons.join('+'))));
    }

    scored.sort((a, b) => b.value.$1.compareTo(a.value.$1));
    final top = scored.first;
    if (top.value.$1 < 20) return null;

    if (scored.length > 1) {
      final second = scored[1].value.$1;
      final hasStrongHint = top.value.$2.contains('名含');
      if (!hasStrongHint && top.value.$1 - second < 12) return null;
    }

    return LocalCoverPick(
      code: code,
      path: top.key.path,
      score: top.value.$1,
      reason: top.value.$2,
    );
  }

  /// Kikoeru 配置里的封面目录；配置没写或不可用时退回 `<Kikoeru>\covers`。
  static Directory? _coversDir() {
    final kiko = AppPaths.kikoeruDir();
    if (kiko == null) return null;
    String? configured;
    try {
      final cfg = File(p.join(kiko.path, 'config', 'config.json'));
      if (cfg.existsSync()) {
        final raw = jsonDecode(cfg.readAsStringSync());
        if (raw is Map<String, dynamic>) {
          final value = (raw['coverFolderDir'] as String? ?? '').trim();
          if (value.isNotEmpty) configured = value;
        }
      }
    } catch (_) {}
    final dir = Directory(configured ?? p.join(kiko.path, 'covers'));
    if (!dir.existsSync()) {
      try {
        dir.createSync(recursive: true);
      } catch (_) {
        return null;
      }
    }
    return dir;
  }

  /// 读 JPEG/PNG/BMP 的宽高；WebP 等读不出就返回 null（交给其它分数决定）。
  static Future<(int, int)?> _imageSize(File file) async {
    try {
      final bytes = await file.openRead(0, 65536).fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      if (bytes.length < 24) return null;
      // PNG: 89 50 4E 47 ... IHDR at 16
      if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
        final w = _be32(bytes, 16);
        final h = _be32(bytes, 20);
        return (w, h);
      }
      // BMP
      if (bytes[0] == 0x42 && bytes[1] == 0x4D) {
        final w = _le32(bytes, 18);
        final h = _le32(bytes, 22).abs();
        return (w, h);
      }
      // JPEG: walk markers
      if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
        var i = 2;
        while (i + 9 < bytes.length) {
          if (bytes[i] != 0xFF) {
            i++;
            continue;
          }
          final marker = bytes[i + 1];
          if (marker == 0xD8 || marker == 0xD9) {
            i += 2;
            continue;
          }
          final len = (bytes[i + 2] << 8) | bytes[i + 3];
          if (len <= 0) break;
          final isSof = (marker >= 0xC0 && marker <= 0xCF) &&
              marker != 0xC4 &&
              marker != 0xC8 &&
              marker != 0xCC;
          if (isSof) {
            final h = (bytes[i + 5] << 8) | bytes[i + 6];
            final w = (bytes[i + 7] << 8) | bytes[i + 8];
            return (w, h);
          }
          i += 2 + len;
        }
      }
    } catch (_) {}
    return null;
  }

  static int _be32(List<int> b, int i) =>
      (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];

  static int _le32(List<int> b, int i) =>
      b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);
}
