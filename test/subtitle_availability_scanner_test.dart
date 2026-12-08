import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:kikoeru_flutter/src/services/subtitle_availability_scanner.dart';
import 'package:kikoeru_flutter/src/services/subtitle_library_service.dart';

Map<String, dynamic> fileItem(String title, {String type = 'file'}) {
  return {'type': type, 'title': title};
}

Map<String, dynamic> folderItem(String title, List<dynamic> children) {
  return {'type': 'folder', 'title': title, 'children': children};
}

void main() {
  group('SubtitleAvailabilityScanner', () {
    test(
      'finds work folders regardless of leading zeros or title suffix',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'kikoflu_subtitle_folder_match_test_',
        );

        try {
          final parsedDir = Directory(
            p.join(tempDir.path, SubtitleLibraryService.parsedFolderName),
          );
          await parsedDir.create(recursive: true);
          final rj00424125 = Directory(p.join(parsedDir.path, 'RJ00424125'));
          final rj01014559 = Directory(
            p.join(parsedDir.path, 'RJ01014559 中文标题'),
          );
          final unrelated = Directory(p.join(parsedDir.path, 'RJ999999'));
          await rj00424125.create(recursive: true);
          await rj01014559.create(recursive: true);
          await unrelated.create(recursive: true);

          final matches = await SubtitleLibraryService.findWorkSubtitleFolders(
            tempDir,
            424125,
          );
          expect(matches.map((d) => p.basename(d.path)), ['RJ00424125']);

          final titleMatches =
              await SubtitleLibraryService.findWorkSubtitleFolders(
                tempDir,
                1014559,
              );
          expect(titleMatches.map((d) => p.basename(d.path)), [
            'RJ01014559 中文标题',
          ]);
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test('collects audio titles recursively from file tree', () {
      final tree = [
        folderItem('Main', [
          fileItem('track01.flac'),
          fileItem('script.srt', type: 'text'),
          folderItem('Bonus', [fileItem('bonus.wav')]),
        ]),
      ];

      expect(SubtitleAvailabilityScanner.collectAudioTitles(tree), {
        'track01.flac',
        'bonus.wav',
      });
    });

    test(
      'finds audio files with matching subtitles in library folders',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'kikoflu_subtitle_scanner_test_',
        );

        try {
          final parsedDir = Directory(
            p.join(
              tempDir.path,
              SubtitleLibraryService.parsedFolderName,
              'RJ00424125 中文标题',
            ),
          );
          await parsedDir.create(recursive: true);
          await File(
            p.join(parsedDir.path, 'track01.srt'),
          ).writeAsString('sub');
          await File(
            p.join(parsedDir.path, 'unmatched.srt'),
          ).writeAsString('sub');

          final tree = [
            folderItem('Main', [
              fileItem('track01.flac'),
              fileItem('track02.wav'),
            ]),
          ];

          final matches = await const SubtitleAvailabilityScanner()
              .findAudioTitlesWithSubtitles(
                libraryDir: tempDir,
                workId: 424125,
                fileTree: tree,
              );

          expect(matches, {'track01.flac'});
        } finally {
          await tempDir.delete(recursive: true);
        }
      },
    );

    test('returns empty set when library directory is missing', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'kikoflu_missing_subtitle_scanner_test_',
      );
      final missingDir = Directory(p.join(tempDir.path, 'missing'));

      try {
        final matches = await const SubtitleAvailabilityScanner()
            .findAudioTitlesWithSubtitles(
              libraryDir: missingDir,
              workId: 123456,
              fileTree: [fileItem('track01.flac')],
            );

        expect(matches, isEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });
  });
}
