import 'package:archive/archive.dart';

class SubtitleLibraryRules {
  static const int maxPathLength = 240;

  static const String parsedFolderName = '已解析';
  static const String unknownFolderName = '未知作品';
  static const String savedFolderName = '已保存';

  static final _workFolderPatterns = [
    // RJ/BJ/VJ + 5~8 位数字，且番号后面允许跟空格+标题。
    // 人工整理的库普遍是 "RJ01707990 中文标题"，原规则要求整段精确相等，
    // 会导致这类作品全部落进"未知作品"，这里放宽为"以番号开头即可"；
    // 老作品存在 5 位番号（如 RJ43106），故下限放到 5 位。
    RegExp(r'^[RrBbVv][Jj]\d{5,8}(?![0-9])'),
    RegExp(r'^\d{6,8}$'),
  ];

  static bool matchesWorkFolderName(String folderName) {
    return _workFolderPatterns.any((pattern) => pattern.hasMatch(folderName));
  }

  static String normalizeWorkFolderName(String folderName) {
    final pureNumberPattern = RegExp(r'^\d{6,8}$');
    if (pureNumberPattern.hasMatch(folderName)) {
      return 'RJ$folderName';
    }

    final prefixedPattern =
        RegExp(r'^([rbv])j(\d{5,8})(.*)$', caseSensitive: false);
    final match = prefixedPattern.firstMatch(folderName);
    if (match != null) {
      final prefix = match.group(1)!.toUpperCase();
      final numbers = match.group(2)!;
      final rest = match.group(3) ?? '';
      return '${prefix}J$numbers$rest';
    }

    return folderName;
  }

  static Set<String> archiveRootItems(Archive archive) {
    final rootItems = <String>{};

    for (final file in archive.files) {
      if (!file.isFile && file.name.isEmpty) continue;

      final parts = file.name.split('/');
      if (parts.isNotEmpty && parts.first.isNotEmpty) {
        rootItems.add(parts.first);
      }
    }

    return rootItems;
  }

  static bool shouldCreateNewFolderForArchive(
    Archive archive,
    String archiveName,
  ) {
    return shouldCreateNewFolder(archiveRootItems(archive), archiveName);
  }

  static bool shouldCreateNewFolder(
    Iterable<String> rootItems,
    String archiveName,
  ) {
    final uniqueRootItems = rootItems.toSet();
    if (uniqueRootItems.length != 1) {
      return true;
    }

    return uniqueRootItems.first != archiveName;
  }
}
