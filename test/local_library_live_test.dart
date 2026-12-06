import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/services/local_library_service.dart';

/// 真机取证：用线上真实云端文件树（经代理抓取）+ 本地真实音声库，
/// 跑 LocalLibraryService.matchCloudTrack，确认真实链路能命中本地文件。
void main() {
  final treePath = Platform.environment['FLU_TEST_TREE_JSON'] ?? '';
  final root = Platform.environment['FLU_TEST_LIBRARY_ROOT'] ?? '';

  test('线上 RJ01707990 文件树 -> 本地库命中', () async {
    if (treePath.isEmpty || root.isEmpty) {
      print('未设置 FLU_TEST_TREE_JSON / FLU_TEST_LIBRARY_ROOT，跳过');
      return;
    }

    final raw = jsonDecode(File(treePath).readAsStringSync());
    final audios = <dynamic>[];
    void walk(dynamic node) {
      if (node is List) {
        for (final n in node) {
          walk(n);
        }
        return;
      }
      if (node is Map) {
        if (node['type'] == 'audio') {
          audios.add(node);
        }
        final children = node['children'];
        if (children is List) walk(children);
      }
    }

    walk(raw);
    // 忽略 topic/mp3 等重复版本时只跑前 30 轨，够取证即可
    print('云端音频节点总数: ${audios.length}');

    var hit = 0;
    for (final node in audios) {
      final local = await LocalLibraryService.matchCloudTrack(
        node,
        rootOverride: root,
      );
      final title = (node as Map)['title'];
      final dur = node['duration'];
      if (local != null) {
        hit++;
        final exists = File(local).existsSync();
        print('命中 | 云端 $title (${dur}s) -> $local (文件存在=$exists)');
      } else {
        print('未命中 | 云端 $title (${dur}s)');
      }
    }

    print('合计: ${audios.length} 轨，命中 $hit');
    expect(hit, greaterThan(0));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
