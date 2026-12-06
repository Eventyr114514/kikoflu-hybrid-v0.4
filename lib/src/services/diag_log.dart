import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_paths.dart';

/// 极简诊断日志：按行追加到磁盘，失败静默。
///
/// 位置优先级：`<exe>\data\diagnostics.log`（便携/发布形态）
/// → `%APPDATA%\com.meteor\KikoFlu\diagnostics.log`（兜底）。
/// 只记关键节点，不做滚动清理，文件很小。
class DiagLog {
  DiagLog._();

  static File? _file;

  static File? _resolveFile() {
    if (_file != null) return _file;
    try {
      final portable = AppPaths.dataRootOrNull;
      if (portable != null) {
        _file = File(p.join(portable.path, 'diagnostics.log'));
        return _file;
      }
      final appData = Platform.environment['APPDATA'];
      final base = appData != null && appData.isNotEmpty
          ? Directory('$appData\\com.meteor\\KikoFlu')
          : Directory.systemTemp;
      if (!base.existsSync()) base.createSync(recursive: true);
      _file = File('${base.path}\\diagnostics.log');
    } catch (_) {
      return null;
    }
    return _file;
  }

  static void add(String message) {
    final file = _resolveFile();
    if (file == null) return;
    try {
      final stamp = DateTime.now().toIso8601String();
      file.writeAsStringSync('$stamp $message\n', mode: FileMode.append, flush: true);
    } catch (_) {
      // 日志失败不能影响主流程
    }
  }
}
