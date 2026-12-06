import 'dart:io';
import '../lib/src/utils/audio_duration_probe.dart';

Future<void> main(List<String> args) async {
  final paths = args.isEmpty
      ? [
          'D:/Adobe After Effects 2023/Ae/sound/26 ASMR/mp3',
        ]
      : args;

  for (final path in paths) {
    final entity = FileSystemEntity.typeSync(path);
    if (entity == FileSystemEntityType.directory) {
      final dir = Directory(path);
      final files = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) {
            final l = f.path.toLowerCase();
            return l.endsWith('.mp3') || l.endsWith('.flac') || l.endsWith('.wav');
          })
          .take(30)
          .toList();
      for (final f in files) {
        final d = await AudioDurationProbe.probe(f.path);
        stdout.writeln('${d == null ? 'null' : d.toStringAsFixed(3)}\t${f.path}');
      }
    } else {
      final d = await AudioDurationProbe.probe(path);
      stdout.writeln('${d == null ? 'null' : d.toStringAsFixed(3)}\t$path');
    }
  }
}
