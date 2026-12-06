import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 程序数据根目录。
///
/// 优先放在 exe 同级的 `data\`（便携/预发布版就是这种形态，整包搬走不丢东西）；
/// 只有该目录不可写时才回退到系统文档目录，避免只读盘上直接崩。
///
/// 首次启用便携目录时会从旧的 `文档\KikoFlu` 复制一份数据库，老用户升级不丢数据。
class AppPaths {
  AppPaths._();

  static Directory? _root;
  static bool _migrated = false;

  static Future<Directory> dataRoot() async {
    final cached = _root;
    if (cached != null) return cached;

    Directory? portable;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      try {
        final exeDir = File(Platform.resolvedExecutable).parent;
        final candidate = Directory(p.join(exeDir.path, 'data'));
        if (!await candidate.exists()) {
          await candidate.create(recursive: true);
        }
        final probe = File(p.join(candidate.path, '.write_probe'));
        await probe.writeAsString('ok', flush: true);
        await probe.delete();
        portable = candidate;
      } catch (_) {
        portable = null;
      }
    }

    if (portable == null) {
      final docs = await getApplicationDocumentsDirectory();
      final fallback = Directory(p.join(docs.path, 'KikoFlu'));
      if (!await fallback.exists()) {
        await fallback.create(recursive: true);
      }
      _root = fallback;
      return fallback;
    }

    _root = portable;
    await _migrateLegacyOnce(portable);
    return portable;
  }

  /// 从旧的 `文档\KikoFlu` 搬一次数据（只补缺失文件，不覆盖已有）。
  static Future<void> _migrateLegacyOnce(Directory target) async {
    if (_migrated || !Platform.isWindows) return;
    _migrated = true;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final legacy = Directory(p.join(docs.path, 'KikoFlu'));
      if (!await legacy.exists()) return;
      if (p.equals(legacy.path, target.path)) return;
      // 发布包可以放一个 .no_migrate 标记：表示「这是干净发行版」，
      // 不要把这台机器上别人的账号/历史搬进来。
      if (await File(p.join(target.path, '.no_migrate')).exists()) return;

      const files = [
        'accounts.db',
        'history.db',
        'subtitle_library.db',
        'diagnostics.log',
        'local_library.log',
      ];
      for (final name in files) {
        final src = File(p.join(legacy.path, name));
        final dst = File(p.join(target.path, name));
        if (await src.exists() && !await dst.exists()) {
          await src.copy(dst.path);
        }
      }
      final legacySnapshots = Directory(p.join(legacy.path, 'snapshots'));
      final targetSnapshots = Directory(p.join(target.path, 'snapshots'));
      if (await legacySnapshots.exists() && !await targetSnapshots.exists()) {
        await _copyDir(legacySnapshots, targetSnapshots);
      }
      final legacyHive = Directory(p.join(legacy.path, 'hive'));
      final targetHive = Directory(p.join(target.path, 'hive'));
      if (await legacyHive.exists() && !await targetHive.exists()) {
        await _copyDir(legacyHive, targetHive);
      }
    } catch (_) {
      // 迁移失败不影响启动，继续用便携目录里的空库。
    }
  }

  static Future<void> _copyDir(Directory from, Directory to) async {
    await to.create(recursive: true);
    await for (final entity in from.list(recursive: true)) {
      final rel = p.relative(entity.path, from: from.path);
      final target = p.join(to.path, rel);
      if (entity is Directory) {
        await Directory(target).create(recursive: true);
      } else if (entity is File) {
        await Directory(p.dirname(target)).create(recursive: true);
        await entity.copy(target);
      }
    }
  }

  /// 同步版本：给无法 async 的调用点（日志等）用，已初始化时直接返回。
  static Directory? get dataRootOrNull => _root;

  /// 随包的 Kikoeru 服务目录：exe 同级优先，其次上一级。
  /// 只用来找封面缓存、配置和端口，不存在时返回 null。
  static Directory? kikoeruDir() {
    if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      return null;
    }
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      for (final path in [
        p.join(exeDir.path, 'Kikoeru'),
        p.join(exeDir.parent.path, 'Kikoeru'),
      ]) {
        final dir = Directory(path);
        if (dir.existsSync()) return dir;
      }
    } catch (_) {}
    return null;
  }

  static Future<File> dataFile(String name) async {
    final root = await dataRoot();
    return File(p.join(root.path, name));
  }

  static Future<Directory> dataDir(String name) async {
    final root = await dataRoot();
    final dir = Directory(p.join(root.path, name));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }
}
