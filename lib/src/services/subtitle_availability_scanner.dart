import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/file_tree_utils.dart';
import 'subtitle_library_service.dart';

class SubtitleAvailabilityScanner {
  const SubtitleAvailabilityScanner();

  Future<Set<String>> findAudioTitlesWithSubtitles({
    required Directory libraryDir,
    required int workId,
    required List<dynamic> fileTree,
  }) async {
    if (!await libraryDir.exists()) {
      return {};
    }

    final audioTitles = collectAudioTitles(fileTree);
    if (audioTitles.isEmpty) {
      return {};
    }

    final matchedAudioTitles = <String>{};
    final folders = await SubtitleLibraryService.findWorkSubtitleFolders(
      libraryDir,
      workId,
    );

    for (final folder in folders) {
      await for (final entity in folder.list(recursive: true)) {
        if (entity is! File) continue;

        final fileName = p.basename(entity.path);
        for (final audioTitle in audioTitles) {
          if (SubtitleLibraryService.isSubtitleForAudio(fileName, audioTitle)) {
            matchedAudioTitles.add(audioTitle);
          }
        }
      }
    }

    return matchedAudioTitles;
  }

  static Set<String> collectAudioTitles(List<dynamic> fileTree) {
    final audioTitles = <String>{};

    void collect(List<dynamic> items) {
      for (final item in items) {
        final title = FileTreeUtils.titleOf(item);
        if (title.isNotEmpty && FileTreeUtils.isAudio(item)) {
          audioTitles.add(title);
        }

        final children = FileTreeUtils.childrenOf(item);
        if (children != null) {
          collect(children);
        }
      }
    }

    collect(fileTree);
    return audioTitles;
  }
}
