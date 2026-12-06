import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/services/local_library_service.dart';

/// 端到端验证：真实云端文件树 + 真实本地库，跑真实的 matchCloudTrack。
///
/// 关注两个指标：
/// 1. 云端轨道命中率 —— 用户在网页上点任意一轨，能播到本地的比例
/// 2. 本地文件覆盖率 —— 本地这部作品的音频，有多少能被云端轨定位到
void main() {
  final libRoot = Platform.environment['FLU_TEST_LIBRARY_ROOT'] ?? '';
  final treePath = Platform.environment['FLU_TEST_TREE_JSON'] ?? '';

  const audioExt = {'.mp3', '.flac', '.wav', '.m4a', '.ogg'};

  test('本地库匹配端到端', () async {
    if (libRoot.isEmpty || treePath.isEmpty) {
      print('未设置 FLU_TEST_LIBRARY_ROOT / FLU_TEST_TREE_JSON，跳过');
      return;
    }

    final treeFile = File(treePath);
    if (!treeFile.existsSync() || !Directory(libRoot).existsSync()) {
      print('测试数据缺失，跳过');
      return;
    }

    final data = jsonDecode(treeFile.readAsStringSync()) as Map<String, dynamic>;

    var works = 0;
    var cloudTracks = 0;
    var cloudHits = 0;
    var localFiles = 0;
    var localCovered = 0;
    final worst = <String>[];

    for (final code in data.keys) {
      final node = data[code] as Map<String, dynamic>;
      final tree = node['tree'];
      if (tree == null) continue;

      final audioNodes = <Map<String, dynamic>>[];
      void collect(dynamic items) {
        if (items is! List) return;
        for (final item in items) {
          if (item is! Map) continue;
          if (item['type'] == 'audio') {
            audioNodes.add(item.cast<String, dynamic>());
          } else if (item['children'] != null) {
            collect(item['children']);
          }
        }
      }

      collect(tree);
      if (audioNodes.isEmpty) continue;

      final localDir = await _findLocalDir(libRoot, code);
      if (localDir == null) continue;

      final localAudio = Directory(localDir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => audioExt.contains(_ext(f.path)))
          .toList();
      if (localAudio.isEmpty) continue;

      works++;
      localFiles += localAudio.length;

      final hitPaths = <String>{};
      for (final audio in audioNodes) {
        final work = Map<String, dynamic>.from((audio['work'] as Map?) ?? const {});
        work.putIfAbsent('source_id', () => code);
        audio['work'] = work;

        cloudTracks++;
        final matched =
            await LocalLibraryService.matchCloudTrack(audio, rootOverride: libRoot);
        if (matched != null) {
          cloudHits++;
          hitPaths.add(matched);
        }
      }

      // 命中集合里属于本作品的本地文件数
      final covered = localAudio.where((f) => hitPaths.contains(f.path)).length;
      localCovered += covered;

      if (covered / localAudio.length < 0.8 && worst.length < 12) {
        worst.add('$code 本地${localAudio.length}轨 覆盖$covered '
            '（云端${audioNodes.length}轨/命中${hitPaths.length}个文件）');
      }
    }

    print('=== 汇总 ===');
    print('作品 $works / 本地音频 $localFiles');
    print('云端轨道命中: $cloudHits/$cloudTracks '
        '(${(100 * cloudHits / cloudTracks).toStringAsFixed(1)}%)');
    print('本地文件被覆盖: $localCovered/$localFiles '
        '(${(100 * localCovered / localFiles).toStringAsFixed(1)}%)');
    if (worst.isNotEmpty) {
      print('覆盖偏低的作品:');
      for (final w in worst) {
        print('  $w');
      }
    }
  });
}

String _ext(String path) {
  final i = path.lastIndexOf('.');
  return i < 0 ? '' : path.substring(i).toLowerCase();
}

Future<String?> _findLocalDir(String root, String code) async {
  for (final category in ['mp3', 'flac', 'other']) {
    final dir = Directory('$root\\$category');
    if (!dir.existsSync()) continue;
    for (final e in dir.listSync()) {
      if (e is! Directory) continue;
      if (e.path.toUpperCase().contains(code.toUpperCase())) return e.path;
    }
  }
  return null;
}
