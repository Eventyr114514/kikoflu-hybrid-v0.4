import 'package:flutter_test/flutter_test.dart';
import 'package:kikoeru_flutter/src/services/audio_file_url_resolver.dart';
import 'package:kikoeru_flutter/src/utils/local_file_url.dart';

void main() {
  const localPath = r'C:\AudioLibrary\flac\RJ001\track.flac';
  const downloadedPath = r'C:\AudioLibrary\DL\1\track.wav';

  AudioFileUrlResolver buildResolver({
    bool preferOnlineSource = false,
    bool skipDownloadCache = false,
    String? explicitLocalPath,
    String? libraryPath,
  }) {
    return AudioFileUrlResolver(
      resolveDownloadedPath: (_, __) async => downloadedPath,
      downloadRootPath: () async => r'C:\AudioLibrary\DL',
      resolveCachedAudioPath: (_) async => null,
      fileExists: (_) async => true,
      resolveLocalLibraryPath: (_) async => libraryPath,
      preferOnlineSource: preferOnlineSource,
      skipDownloadCache: skipDownloadCache,
    );
  }

  Map<String, dynamic> buildFile({String? localPath}) {
    return {
      'hash': 'hash-1',
      'title': 'track.wav',
      'duration': 12.0,
      if (localPath != null) 'localPath': localPath,
      'mediaStreamUrl': '/api/media/stream/hash-1',
    };
  }

  test('local library wins over DL downloaded copy', () async {
    final resolver = buildResolver(libraryPath: localPath);
    final url = await resolver.resolveOnline(
      file: buildFile(),
      workId: 1,
      host: 'https://one.example',
      token: 'token',
      downloadedFiles: const {},
      fileRelativePaths: const {},
    );

    expect(LocalFileUrl.pathFromUrl(url), localPath);
  });

  test('explicit localPath wins over local library and DL', () async {
    final resolver = buildResolver(libraryPath: localPath);
    final explicit = r'C:\AudioLibrary\mp3\RJ001\track.mp3';
    final url = await resolver.resolveOnline(
      file: buildFile(localPath: explicit),
      workId: 1,
      host: 'https://one.example',
      token: 'token',
      downloadedFiles: const {},
      fileRelativePaths: const {},
    );

    expect(LocalFileUrl.pathFromUrl(url), explicit);
  });

  test('preferOnlineSource skips local library and DL', () async {
    final resolver = buildResolver(
      preferOnlineSource: true,
      libraryPath: localPath,
    );
    final url = await resolver.resolveOnline(
      file: buildFile(),
      workId: 1,
      host: 'https://one.example',
      token: 'token',
      downloadedFiles: const {},
      fileRelativePaths: const {},
    );

    expect(url, 'https://one.example/api/media/stream/hash-1?token=token');
    expect(LocalFileUrl.pathFromUrl(url), isNull);
  });

  test('DL remains fallback when local library misses', () async {
    final resolver = buildResolver(libraryPath: null);
    final url = await resolver.resolveOnline(
      file: buildFile(),
      workId: 1,
      host: 'https://one.example',
      token: 'token',
      downloadedFiles: const {},
      fileRelativePaths: const {},
    );

    expect(LocalFileUrl.pathFromUrl(url), downloadedPath);
  });

  test('local file tree skips DL and keeps the local stream', () async {
    final resolver = buildResolver(skipDownloadCache: true, libraryPath: null);
    final url = await resolver.resolveOnline(
      file: buildFile(),
      workId: 1,
      host: 'http://127.0.0.1:18891',
      token: 'token',
      downloadedFiles: const {},
      fileRelativePaths: const {},
    );

    expect(url, 'http://127.0.0.1:18891/api/media/stream/hash-1?token=token');
    expect(LocalFileUrl.pathFromUrl(url), isNull);
  });
}
