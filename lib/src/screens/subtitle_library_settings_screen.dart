import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:file_picker/file_picker.dart';

import '../services/subtitle_library_service.dart';
import '../utils/snackbar_util.dart';
import '../widgets/settings_section.dart';

/// 字幕库位置设置。
///
/// 这里把两个概念分开：
/// - 应用字幕库：已解压/已整理的字幕文件，首页角标和详情页直接读取；
/// - 压缩包源目录：可选，例如 ALL。只索引 zip 文件名，打开作品时才按番号
///   解压该作品对应的一个包，不会把几万个包批量展开。
class SubtitleLibrarySettingsScreen extends ConsumerStatefulWidget {
  const SubtitleLibrarySettingsScreen({super.key});

  @override
  ConsumerState<SubtitleLibrarySettingsScreen> createState() =>
      _SubtitleLibrarySettingsScreenState();
}

class _SubtitleLibrarySettingsScreenState
    extends ConsumerState<SubtitleLibrarySettingsScreen> {
  String? _libraryPath;
  String? _sourcePath;
  int _sourceArchives = 0;
  int _sourceWorks = 0;
  bool _loading = true;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final library = await SubtitleLibraryService.getSubtitleLibraryDirectory();
      final source = await SubtitleLibraryService.getSubtitleSourceDirectory();
      final stats = source == null
          ? (archives: 0, works: 0, scannedAt: null as DateTime?)
          : await SubtitleLibraryService.getSourceIndexStats();
      if (!mounted) return;
      setState(() {
        _libraryPath = library.path;
        _sourcePath = source?.path;
        _sourceArchives = stats.archives;
        _sourceWorks = stats.works;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      SnackBarUtil.showError(context, '读取字幕库设置失败：$e');
    }
  }

  Future<String?> _pickDirectory() async {
    final picked = await FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择目录',
    );
    if (picked == null || picked.trim().isEmpty) return null;
    return picked;
  }

  Future<void> _chooseLibrary() async {
    final picked = await _pickDirectory();
    if (picked == null) return;
    try {
      final dir = await SubtitleLibraryService.setSubtitleLibraryDirectory(picked);
      await _load();
      if (mounted) {
        SnackBarUtil.showSuccess(context, '字幕库已切换到：${dir.path}');
      }
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '切换字幕库失败：$e');
    }
  }

  Future<void> _resetLibrary() async {
    try {
      final dir = await SubtitleLibraryService.resetSubtitleLibraryDirectory();
      await _load();
      if (mounted) {
        SnackBarUtil.showSuccess(context, '已恢复默认字幕库：${dir.path}');
      }
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '恢复默认字幕库失败：$e');
    }
  }

  Future<void> _chooseSource() async {
    final picked = await _pickDirectory();
    if (picked == null) return;
    try {
      await SubtitleLibraryService.setSubtitleSourceDirectory(picked);
      await _scanSource(showSnackbar: false);
      await _load();
      if (mounted) {
        SnackBarUtil.showSuccess(context, '字幕压缩包源目录已设置');
      }
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '设置源目录失败：$e');
    }
  }

  Future<void> _clearSource() async {
    await SubtitleLibraryService.setSubtitleSourceDirectory(null);
    await _load();
    if (mounted) SnackBarUtil.showSuccess(context, '已清除字幕压缩包源目录');
  }

  Future<void> _scanSource({bool showSnackbar = true}) async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final stats = await SubtitleLibraryService.getSourceIndexStats(
        forceRefresh: true,
      );
      if (!mounted) return;
      setState(() {
        _sourceArchives = stats.archives;
        _sourceWorks = stats.works;
        _scanning = false;
      });
      if (showSnackbar) {
        SnackBarUtil.showSuccess(
          context,
          '扫描完成：${stats.archives} 个压缩包，命中 ${stats.works} 个作品番号',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _scanning = false);
      if (showSnackbar) SnackBarUtil.showError(context, '扫描源目录失败：$e');
    }
  }

  Future<void> _openFolder(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      await launchUrl(Uri.file(path));
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '打开目录失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsSubpageScaffold(
      title: '字幕库位置',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                SettingsSectionList(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.folder_copy_outlined),
                      title: const Text('应用字幕库'),
                      subtitle: Text(
                        _libraryPath ?? '',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.folder_open),
                        onPressed: () => _openFolder(_libraryPath),
                        tooltip: '打开目录',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _chooseLibrary,
                            icon: const Icon(Icons.drive_folder_upload),
                            label: const Text('更换位置'),
                          ),
                          OutlinedButton.icon(
                            onPressed:
                                SubtitleLibraryService.hasCustomSubtitleLibraryPath()
                                    ? _resetLibrary
                                    : null,
                            icon: const Icon(Icons.restore),
                            label: const Text('恢复默认'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SettingsSectionList(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: const Text('字幕压缩包源目录（可选）'),
                      subtitle: Text(
                        _sourcePath == null
                            ? '未设置。设置后可把 ALL 这类 zip 目录当源，按需解压单个作品。'
                            : '$_sourcePath\n'
                                '已索引 $_sourceArchives 个 zip / $_sourceWorks 个作品番号',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.folder_open),
                        onPressed: () => _openFolder(_sourcePath),
                        tooltip: '打开目录',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _chooseSource,
                            icon: const Icon(Icons.folder_open),
                            label: Text(_sourcePath == null ? '选择源目录' : '更换源目录'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _scanning || _sourcePath == null
                                ? null
                                : () => _scanSource(),
                            icon: _scanning
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child:
                                        CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh),
                            label: const Text('重新扫描'),
                          ),
                          if (_sourcePath != null)
                            TextButton.icon(
                              onPressed: _clearSource,
                              icon: const Icon(Icons.close),
                              label: const Text('清除'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  color: colorScheme.surfaceContainerHighest,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '识别逻辑',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        SizedBox(height: 8),
                        Text(
                          '1. 应用字幕库按番号匹配，所有作品共用同一个位置；\n'
                          '2. 源目录只索引 zip 文件名，不批量解压；打开作品时才解压'
                          '当前作品对应的 zip 到应用库；\n'
                          '3. 新音声入库后，只要番号已在应用库或源目录中，'
                          '首页和详情页会自动命中；\n'
                          '4. 后补的字幕放进源目录后，重新扫描或再次打开该作品即可识别。',
                          style: TextStyle(fontSize: 13, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
