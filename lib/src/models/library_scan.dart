/// FLU 全库扫描的进度与结果模型。
///
/// Kikoeru 服务端通过 `/api/scan/library-status` 返回快照，FLU 轮询后
/// 转成这个模型，供刷新/入库弹窗显示。
class LibraryScanProgress {
  final String phase;
  final int total;
  final int processed;
  final int added;
  final int updated;
  final int skipped;
  final int failed;
  final List<String> current;
  final String? message;
  final String? error;
  final bool running;
  final String? startedAt;
  final String? finishedAt;

  const LibraryScanProgress({
    this.phase = 'idle',
    this.total = 0,
    this.processed = 0,
    this.added = 0,
    this.updated = 0,
    this.skipped = 0,
    this.failed = 0,
    this.current = const [],
    this.message,
    this.error,
    this.running = false,
    this.startedAt,
    this.finishedAt,
  });

  factory LibraryScanProgress.fromJson(Map<String, dynamic> json) {
    int readInt(String key) {
      final value = json[key];
      return value is num ? value.toInt() : 0;
    }

    final rawCurrent = json['current'];
    final current = rawCurrent is List
        ? rawCurrent.whereType<String>().toList(growable: false)
        : const <String>[];

    return LibraryScanProgress(
      phase: json['phase'] as String? ?? 'idle',
      total: readInt('total'),
      processed: readInt('processed'),
      added: readInt('added'),
      updated: readInt('updated'),
      skipped: readInt('skipped'),
      failed: readInt('failed'),
      current: current,
      message: json['message'] as String?,
      error: json['error'] as String?,
      running: json['running'] == true,
      startedAt: json['startedAt'] as String?,
      finishedAt: json['finishedAt'] as String?,
    );
  }

  double? get fraction {
    if (total <= 0) return null;
    return (processed / total).clamp(0.0, 1.0).toDouble();
  }

  String get phaseLabel {
    switch (phase) {
      case 'listing':
        return '正在扫描目录';
      case 'processing':
        return '正在入库';
      case 'finished':
        return '扫描完成';
      case 'error':
        return '扫描失败';
      default:
        return running ? '正在扫描' : '等待扫描';
    }
  }
}

class LibraryScanResult {
  final bool started;
  final bool finished;
  final int added;
  final int totalBefore;
  final int totalAfter;
  final String message;
  final String? error;
  final LibraryScanProgress? progress;

  const LibraryScanResult({
    required this.started,
    required this.finished,
    required this.added,
    required this.totalBefore,
    required this.totalAfter,
    required this.message,
    this.error,
    this.progress,
  });

  bool get success => started && finished && error == null;
}

/// 单部本地作品刷新过程中的阶段快照。
class LocalWorkRefreshProgress {
  final String phase;
  final String message;
  final int? processed;
  final int? total;
  final String? current;

  const LocalWorkRefreshProgress({
    required this.phase,
    required this.message,
    this.processed,
    this.total,
    this.current,
  });

  double? get fraction {
    final totalValue = total;
    if (totalValue == null || totalValue <= 0) return null;
    return ((processed ?? 0) / totalValue).clamp(0.0, 1.0).toDouble();
  }
}

/// 单部作品重新定位/重扫的结果。
class LocalWorkRefreshResult {
  final bool success;
  final int workId;
  final String code;
  final bool moved;
  final int duplicates;
  final String oldRootFolder;
  final String oldDir;
  final String newRootFolder;
  final String newDir;
  final int previousTrackCount;
  final int trackCount;
  final bool workScanQueued;
  final bool durationCompleted;
  final String message;
  final String? error;

  const LocalWorkRefreshResult({
    required this.success,
    required this.workId,
    required this.code,
    this.moved = false,
    this.duplicates = 0,
    this.oldRootFolder = '',
    this.oldDir = '',
    this.newRootFolder = '',
    this.newDir = '',
    this.previousTrackCount = 0,
    this.trackCount = 0,
    this.workScanQueued = false,
    this.durationCompleted = false,
    required this.message,
    this.error,
  });

  String get oldPath => '$oldRootFolder/${oldDir.replaceAll(r'\', '/')}';
  String get newPath => '$newRootFolder/${newDir.replaceAll(r'\', '/')}';

  String get summary {
    if (!success) return error ?? message;
    final parts = <String>[];
    if (moved) {
      parts.add('已重新定位：$oldPath → $newPath');
    } else {
      parts.add('目录未移动：$newPath');
    }
    parts.add('文件清单 $trackCount 项（原 $previousTrackCount 项）');
    if (duplicates > 1) {
      parts.add('发现 $duplicates 个同番号目录，已使用最匹配的一个');
    }
    if (workScanQueued && !durationCompleted) {
      parts.add('音频时长仍在后台补扫');
    } else if (durationCompleted) {
      parts.add('音频时长已补齐');
    }
    return parts.join('；');
  }
}
