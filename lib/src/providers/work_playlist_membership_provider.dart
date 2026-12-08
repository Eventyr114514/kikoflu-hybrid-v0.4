import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/playlist.dart';
import 'auth_provider.dart';
import '../utils/server_utils.dart';

/// 详情页顶栏播放列表按钮的状态：作品是否已在任意一个歌单中。
/// 与 AddToPlaylistDialog 使用同一套 one 站接口，但这里只需要一个布尔值。
final workPlaylistMembershipProvider =
    FutureProvider.autoDispose.family<bool, int>((ref, workId) async {
  final auth = ref.watch(
    authProvider.select((state) => (
      host: state.host ?? '',
      token: state.token ?? '',
    )),
  );
  if (auth.host.isEmpty ||
      auth.token.isEmpty ||
      !ServerUtils.isOfficialServer(auth.host)) {
    return false;
  }

  final apiService = ref.read(kikoeruApiServiceProvider);
  try {
    final playlists = <Playlist>[];
    for (var page = 1; page <= 5; page++) {
      final result = await apiService
          .getUserPlaylists(page: page, pageSize: 96, filterBy: 'all')
          .timeout(const Duration(seconds: 8));
      final raw = result['playlists'] as List? ?? const [];
      playlists.addAll(
        raw.whereType<Map>().map(
              (item) =>
                  Playlist.fromJson(Map<String, dynamic>.from(item)),
            ),
      );
      if (raw.length < 96) break;
    }
    if (playlists.isEmpty) return false;

    final checks = await Future.wait(
      playlists.map((playlist) async {
        try {
          for (var page = 1; page <= 5; page++) {
            final response = await apiService
                .getPlaylistWorks(
                  playlistId: playlist.id,
                  page: page,
                  pageSize: 96,
                )
                .timeout(const Duration(seconds: 8));
            final works = response['works'] as List? ?? const [];
            if (works.any((work) => work['id'] == workId)) return true;
            if (works.length < 96) break;
          }
        } catch (_) {
          // 单个歌单查询失败不影响其他歌单的状态判断。
        }
        return false;
      }),
    );
    return checks.any((value) => value);
  } catch (_) {
    return false;
  }
});
