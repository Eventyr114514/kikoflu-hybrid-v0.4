import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/services/local_library_service.dart';

/// 迁移后校验：新根 G:\26 ASMR 能被索引，且线上真实云端轨能命中新位置的本地文件。
void main() {
  const newRoot = r'G:\26 ASMR';

  test('新根目录索引与命中校验', () async {
    final sw = Stopwatch()..start();
    final count = await LocalLibraryService.indexedWorkCount(
      forceRebuild: true,
      rootOverride: newRoot,
    );
    print('G 盘索引: $count 个番号作品，耗时 ${sw.elapsedMilliseconds}ms');
    expect(count, greaterThan(1400));

    final raw = jsonDecode(
      File(r'D:\Tool\tmp\rj01707990-tree.json').readAsStringSync(),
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
