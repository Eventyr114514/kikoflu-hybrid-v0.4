import 'dart:io';

import 'subtitle_availability_scanner.dart';
import 'subtitle_library_service.dart';

typedef SubtitleLibraryDirectoryProvider = Future<Directory> Function();

typedef SubtitleAvailabilityEnsurer = Future<bool> Function(int workId);

typedef SubtitleMatchFinder =
    Future<Set<String>> Function({
      required Directory libraryDir,
      required int workId,
      required List<dynamic> fileTree,
    });

class SubtitleMatchLoader {
  const SubtitleMatchLoader({
    this.libraryDirectoryProvider =
        SubtitleLibraryService.getSubtitleLibraryDirectory,
    this.ensureSubtitles = SubtitleLibraryService.ensureWorkSubtitlesAvailable,
    this.findMatches = _defaultFindMatches,
  });

  final SubtitleLibraryDirectoryProvider libraryDirectoryProvider;
  final SubtitleAvailabilityEnsurer ensureSubtitles;
  final SubtitleMatchFinder findMatches;

  Future<Set<String>> loadMatches({
    required int workId,
    required List<dynamic> fileTree,
  }) async {
    // 先确保该作品的字幕在字幕库中：如果用户配置了 zip 源目录，
    // 这里只会解压当前作品对应的压缩包，不会批量展开整个源目录。
    await ensureSubtitles(workId);
    final libraryDir = await libraryDirectoryProvider();
    return findMatches(
      libraryDir: libraryDir,
      workId: workId,
      fileTree: fileTree,
    );
  }

  static Future<Set<String>> _defaultFindMatches({
    required Directory libraryDir,
    required int workId,
    required List<dynamic> fileTree,
  }) {
    return const SubtitleAvailabilityScanner().findAudioTitlesWithSubtitles(
      libraryDir: libraryDir,
      workId: workId,
      fileTree: fileTree,
    );
  }
}
