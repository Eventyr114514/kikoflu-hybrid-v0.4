import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/services/local_library_service.dart';

/// 本地库索引与命中校验（测试数据通过环境变量提供）。
void main() {
  final newRoot = Platform.environment['FLU_TEST_LIBRARY_ROOT'] ?? '';
  final treePath = Platform.environment['FLU_TEST_TREE_JSON'] ?? '';

  test('新根目录索引与命中校验', () async {
    if (newRoot.isEmpty || treePath.isEmpty) {
      print('未设置 FLU_TEST_LIBRARY_ROOT / FLU_TEST_TREE_JSON，跳过');
      return;
    }

    final sw = Stopwatch()..start();
    final count = await LocalLibraryService.indexedWorkCount(
      forceRebuild: true,
      rootOverride: newRoot,
    );
    print('索引: $count 个番号作品，耗时 ${sw.elapsedMilliseconds}ms');
    expect(count, greaterThan(0));

    final raw = jsonDecode(
      File(treePath).readAsStringSync(),
    );
    final audios = <dynamic>[];
    void walk(dynamic n) {
      if (n is List) {
        for (final e in n) {
          walk(e);
        }
      } else if (n is Map) {
        if (n['type'] == 'audio') audios.add(n);
        final c = n['children'];
        if (c is List) walk(c);
      }
    }

    walk(raw);
    var hit = 0;
    for (final node in audios) {
      final local = await LocalLibraryService.matchCloudTrack(
        node,
        rootOverride: newRoot,
      );
      if (local != null && File(local).existsSync()) hit++;
    }
    print('线上 RJ01707990: ${audios.length} 轨，命中并存在 $hit 条');
    expect(hit, greaterThan(20));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
