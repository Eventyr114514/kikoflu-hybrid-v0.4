import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/playlists_provider.dart';
import '../providers/works_provider.dart';
import '../services/app_paths.dart';
import '../services/download_path_service.dart';
import '../services/local_cover_service.dart';
import '../services/local_library_service.dart';
import '../services/local_source_service.dart';
import '../utils/snackbar_util.dart';
import '../widgets/inline_link.dart';
import '../widgets/settings_section.dart';
import '../widgets/task_progress_dialog.dart';
import 'package:path/path.dart' as p;

/// 本地音声库设置页。
///
/// 顺序：说明 → 入库目录 → 账号数据快照 → 当前目录。
/// 说明卡集中解释「为什么有两个目录」「入库是怎么发生的」「快照有什么用」。
class LocalLibrarySettingsScreen extends StatefulWidget {
  const LocalLibrarySettingsScreen({super.key});

  @override
  State<LocalLibrarySettingsScreen> createState() =>
      _LocalLibrarySettingsScreenState();
}

class _LocalLibrarySettingsScreenState extends State<LocalLibrarySettingsScreen> {
  bool _busy = false;
  bool _serverBusy = false;
  bool _coverBusy = false;
  bool _coverEnabled = true;
  DateTime? _snapshotAt;
  String? _resolvedHost;
  List<String> _scanRoots = const [];
  List<String> _libraryRoots = const [];

  @override
  void initState() {
    super.initState();
    _loadSnapshotTime();
    _probeHost();
    _loadScanRoots();
    _libraryRoots = LocalLibraryService.rootPaths;
    _coverEnabled = LocalCoverService.enabled;
  }

  // ------------------------------------------------------------ 入库目录

  void _loadScanRoots() {
    final roots = LocalSourceService.instance.readScanRoots();
    if (!mounted) return;
    setState(() => _scanRoots = roots);
  }

  Future<void> _applyScanRoots(List<String> next, String success) async {
    final ok = await LocalSourceService.instance.writeScanRoots(next);
    if (!ok) {
      if (mounted) SnackBarUtil.showError(context, '写入配置失败，检查 Kikoeru 目录是否可写');
      return;
    }
    final restarted = await LocalSourceService.instance.restartServer();
    if (!mounted) return;
    setState(() => _scanRoots = next);
    SnackBarUtil.showInfo(
      context,
      restarted ? success : '配置已保存，服务重启失败，请手动重启',
    );
    _probeHost();
  }

  Future<void> _addScanRoot() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final selected = await DownloadPathService.pickCustomDirectory();
      if (selected == null || selected.isEmpty) return;
      if (_scanRoots.contains(selected)) {
        if (mounted) SnackBarUtil.showInfo(context, '这个目录已经在列表里了');
        return;
      }
      await _applyScanRoots([..._scanRoots, selected], '已添加入库目录，服务已重启');
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '添加失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeScanRoot(String path) async {
    if (_busy) return;
    if (_scanRoots.length <= 1) {
      SnackBarUtil.showInfo(context, '至少保留一个入库目录');
      return;
    }
    setState(() => _busy = true);
    try {
      final next = _scanRoots.where((item) => item != path).toList();
      await _applyScanRoots(next, '已移除，服务已重启（库内旧作品不会自动删除）');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _useDefaultScanRoot() async {
    final defaultRoot = _scanRoots.isNotEmpty
        ? _scanRoots.first
        : LocalSourceService.instance.defaultLibraryPath;
    if (defaultRoot == null || defaultRoot.isEmpty) {
      if (mounted) SnackBarUtil.showError(context, '没有找到包内默认目录，请手动添加');
      return;
    }
    if (_busy) return;
    if (_scanRoots.contains(defaultRoot)) {
      SnackBarUtil.showInfo(context, '默认目录已在列表里');
      return;
    }
    setState(() => _busy = true);
    try {
      await _applyScanRoots([..._scanRoots, defaultRoot], '已加回默认目录，服务已重启');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ 本地服务

  Future<void> _probeHost() async {
    final host = await LocalSourceService.instance.resolveHost();
    if (!mounted) return;
    setState(() => _resolvedHost = host);
  }

  Future<void> _editHost() async {
    final controller = TextEditingController(
      text: LocalSourceService.instance.savedHost ?? LocalSourceService.instance.host,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('本地服务地址'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'http://127.0.0.1:18889',
                helperText: '留空表示自动探测本机地址',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value == null) return;
    await LocalSourceService.instance
        .configure(host: value.isEmpty ? '127.0.0.1:18889' : value);
    await _probeHost();
    if (!mounted) return;
    SnackBarUtil.showInfo(
      context,
      _resolvedHost == null ? '已保存，但当前连不上该地址' : '已连接 $_resolvedHost',
    );
  }

  Future<void> _triggerServerScan() async {
    if (_serverBusy) return;
    setState(() => _serverBusy = true);
    final controller = showTaskProgress(context, title: '扫描入库');
    try {
      final service = LocalSourceService.instance;
      service.invalidate();
      controller.update(phase: '检查本地服务', message: '正在确认 Kikoeru 服务…');
      final host = await service.resolveHost();
      if (host == null) {
        final started = await service.ensureRunning();
        if (!started) {
          controller.fail('本地服务未启动，且拉起失败');
          return;
        }
      }

      final result = await service.scanLibrary(
        onProgress: controller.applyScan,
      );
      if (!result.success) {
        controller.fail(
          '${result.message}${result.error == null ? '' : '：${result.error}'}',
        );
        return;
      }

      final container = ProviderScope.containerOf(context, listen: false);
      await container.read(worksProvider.notifier).refresh(resetPage: true);
      final summary = result.added > 0
          ? '新增 ${result.added} 部，当前 ${result.totalAfter} 部'
          : '无新增，当前 ${result.totalAfter} 部';
      controller.finish(message: summary);
    } catch (e) {
      controller.fail('扫描失败：$e');
    } finally {
      if (mounted) setState(() => _serverBusy = false);
    }
  }

  // ------------------------------------------------------------ 快照

  Future<void> _loadSnapshotTime() async {
    final at = await LocalSourceService.instance.snapshotSavedAt('playlists');
    if (!mounted) return;
    setState(() => _snapshotAt = at);
  }

  Future<void> _syncSnapshot() async {
    if (_busy) return;
    setState(() => _busy = true);
    final controller = showTaskProgress(context, title: '同步账号快照');
    try {
      final container = ProviderScope.containerOf(context, listen: false);
      final result = await container
          .read(playlistsProvider.notifier)
          .syncFullSnapshot(
        onProgress: (progress) {
          if (progress.phase == 'playlists') {
            controller.update(
              phase: '读取歌单',
              message: progress.message,
              total: progress.total,
              processed: progress.current,
              current: '第 ${progress.current} 页',
            );
          } else if (progress.phase == 'works') {
            controller.update(
              phase: '同步歌单作品',
              message: progress.message,
              total: progress.total,
              processed: progress.current,
              current: progress.currentName,
              added: progress.worksCount,
            );
          }
        },
      );
      await _loadSnapshotTime();
      if (!mounted) return;
      final suffix = result.failedPlaylists > 0
          ? '，${result.failedPlaylists} 个歌单同步失败'
          : '';
      controller.finish(
        message: '已同步 ${result.playlistCount} 个歌单 / '
            '${result.workCount} 部作品$suffix',
      );
      SnackBarUtil.showSuccess(
        context,
        '快照已更新：${result.playlistCount} 个歌单，${result.workCount} 部作品',
      );
    } catch (e) {
      controller.fail('同步失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatTime(DateTime time) {
    final local = time.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  // ------------------------------------------------------------ 当前目录

  Future<void> _addLibraryRoot() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final selected = await DownloadPathService.pickCustomDirectory();
      if (selected == null || selected.isEmpty) return;
      if (_libraryRoots.contains(selected)) {
        if (mounted) SnackBarUtil.showInfo(context, '这个目录已经在列表里了');
        return;
      }
      await LocalLibraryService.setRootPaths([..._libraryRoots, selected]);
      LocalLibraryService.invalidateCache();
      if (!mounted) return;
      setState(() => _libraryRoots = LocalLibraryService.rootPaths);
      SnackBarUtil.showInfo(context, '已添加，多个目录会一起参与本地命中');
    } catch (e) {
      if (mounted) SnackBarUtil.showError(context, '添加失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _replaceLibraryRoot(String oldPath) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final selected = await DownloadPathService.pickCustomDirectory();
      if (selected == null || selected.isEmpty) return;
      final next = _libraryRoots.map((e) => e == oldPath ? selected : e).toList();
      await LocalLibraryService.setRootPaths(next);
      LocalLibraryService.invalidateCache();
      if (!mounted) return;
      setState(() => _libraryRoots = LocalLibraryService.rootPaths);
      SnackBarUtil.showInfo(context, '已更换目录');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLibraryRoot(String path) async {
    final next = _libraryRoots.where((e) => e != path).toList();
    await LocalLibraryService.setRootPaths(next);
    LocalLibraryService.invalidateCache();
    if (!mounted) return;
    setState(() => _libraryRoots = LocalLibraryService.rootPaths);
    SnackBarUtil.showInfo(context, next.isEmpty ? '已清空本地库目录' : '已移除该目录');
  }

  Future<void> _rebuildIndex() async {
    if (_busy) return;
    setState(() => _busy = true);
    final controller = showTaskProgress(context, title: '重建本地索引');
    try {
      controller.update(phase: '建立索引', message: '正在读取本地音声目录…');
      LocalLibraryService.invalidateCache();
      final sw = Stopwatch()..start();
      final count = await LocalLibraryService.indexedWorkCount(forceRebuild: true);
      controller.finish(
        message: '索引完成：$count 个番号作品，耗时 ${sw.elapsedMilliseconds}ms',
      );
    } catch (e) {
      controller.fail('重建索引失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ 本地封面

  Future<void> _applyLocalCovers() async {
    if (_coverBusy) return;
    setState(() => _coverBusy = true);
    final controller = showTaskProgress(context, title: '应用本地封面');
    try {
      final roots = LocalLibraryService.rootPaths;
      if (roots.isEmpty) {
        controller.fail('先在「当前目录」里加一个目录');
        return;
      }
      controller.update(phase: '扫描封面', message: '正在用本地封面覆盖 DL 封面…');
      final result = await LocalCoverService.applyForRoots(roots, overwrite: true);
      controller.finish(
        message: '应用 ${result.applied} 部，未找到合格本地图 ${result.notFound} 部',
      );
    } catch (e) {
      controller.fail('应用本地封面失败：$e');
    } finally {
      if (mounted) setState(() => _coverBusy = false);
    }
  }

  Future<void> _toggleCover(bool value) async {
    await LocalCoverService.setEnabled(value);
    if (!mounted) return;
    setState(() => _coverEnabled = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dataRoot = AppPaths.dataRootOrNull?.path;

    return SettingsSubpageScaffold(
      title: '本地音声库',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---------------------------------------------------- 说明
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '本地音声库说明',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '本地音声库 = 你硬盘上的音声文件夹。程序不复制、不改名任何文件，'
                    '只是「读目录、建索引」，让播放时优先用本地音频：',
                    style: TextStyle(fontSize: 13, height: 1.7),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '• 播放省流：同一部作品本地有，就直接播本地文件，不走网络、不用代理。\n'
                    '• 离线兜底：one 站连不上时，首页仍能按本地库浏览、播放。\n'
                    '• 双源合并：在线时 one 站条目在前，本地独有的作品补在后面。',
                    style: TextStyle(fontSize: 13, height: 1.7),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '举个例（「入库目录」和「当前目录」都按这个结构找作品）',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          r'D:\音声\RJ01108485 某作品\01.mp3 这样一层就够；'
                          r'D:\音声\mp3\RJ01108485 ... 这种老的分类结构也照样能扫到。'
                          '唯一要求是「作品目录名以 RJ 号开头」，层级深浅不限。',
                          style: TextStyle(fontSize: 12.5, height: 1.7),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '入库是怎么发生的',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '1）每次启动客户端，向本机 Kikoeru 发一次全库扫描，扫到新作品就入库，'
                    '并在底部弹一条「本次入库 X 个音声文件」，约 5 秒淡出；\n'
                    '2）平时不常驻监听文件夹，避免把下载中的半个文件当成完整作品，'
                    '也避免几千部库长期占磁盘；\n'
                    '3）刚放进去东西想立刻看到，点下面的「立即扫描入库」即可。',
                    style: TextStyle(fontSize: 13, height: 1.7),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '两个「目录」的区别',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '• 入库目录：交给 Kikoeru 服务扫描、进库，决定首页能看到哪些作品；\n'
                    '• 当前目录：客户端自己建索引，用于「同一番号直接播本地文件」的命中；\n'
                    '两者可以指向同一批文件夹，也可以不同。多个目录会同时生效，'
                    '若同一番号在多处重复，只保留修改时间最新的那一份参与匹配。',
                    style: TextStyle(fontSize: 13, height: 1.7),
                  ),
                  if (dataRoot != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      '程序数据目录（数据库、日志、快照都在这里）：',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 2),
                    InlineLink(
                      text: dataRoot,
                      icon: Icons.folder_outlined,
                      onTap: () => SnackBarUtil.showInfo(context, '整包搬走时连同 data 一起复制即可'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ---------------------------------------------------- 入库目录
          Text('入库目录（Kikoeru 扫描根）', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.dns_outlined, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InlineLink(
                          text: _resolvedHost ??
                              '${LocalSourceService.instance.host}（未连通，自动探测中）',
                          icon: null,
                          onTap: _editHost,
                          maxLines: 1,
                        ),
                      ),
                      TextButton(onPressed: _editHost, child: const Text('修改地址')),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '这一项不是文件夹，是本机 Kikoeru 服务的地址。随包的 Kikoeru 负责把下面的'
                    '「入库目录」扫成作品库，客户端通过这个地址读列表、播音频。一般不用改：'
                    '启动脚本会自动换端口，客户端读 Kikoeru\\port.txt 跟随。'
                    '只有当你把 Kikoeru 装在别的电脑、或换了端口时，才需要点蓝字手动改。',
                    style: TextStyle(fontSize: 11.5, height: 1.6, color: scheme.onSurfaceVariant),
                  ),
                  const Divider(height: 24),
                  if (_scanRoots.isEmpty)
                    Text(
                      '没读到服务端配置：确认 Kikoeru 目录与客户端同级（或在其上一级）。',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    )
                  else
                    ..._scanRoots.map(
                      (path) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: InlineLink(
                                text: path,
                                icon: Icons.folder_outlined,
                                onTap: () => SnackBarUtil.showInfo(
                                  context,
                                  '入库目录由 Kikoeru 服务扫描；点「添加入库目录」可换到别处',
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: '移除',
                              onPressed: _busy ? null : () => _removeScanRoot(path),
                              icon: const Icon(Icons.remove_circle_outline, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '这些文件夹会被 Kikoeru 扫描进库；作品目录名以 RJ 号开头即可。',
                    style: TextStyle(fontSize: 12, height: 1.6, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : _addScanRoot,
                        icon: const Icon(Icons.create_new_folder_outlined),
                        label: const Text('添加入库目录'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _serverBusy ? null : _triggerServerScan,
                        icon: const Icon(Icons.playlist_add_check),
                        label: const Text('立即扫描入库'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _loadScanRoots,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重新读取'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _useDefaultScanRoot,
                        icon: const Icon(Icons.restore),
                        label: const Text('用默认目录'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ---------------------------------------------------- 快照
          Text('账号数据快照', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _snapshotAt == null ? Icons.cloud_off : Icons.cloud_done_outlined,
                        size: 18,
                        color: _snapshotAt == null ? scheme.onSurfaceVariant : scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _snapshotAt == null
                              ? '尚无快照（连上 one 站后自动生成）'
                              : '已保存于 ${_formatTime(_snapshotAt!)}',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '把 one 站的歌单和收藏存一份到本地，断网时也能看。',
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  InlineLink(
                    text: p.join(LocalSourceService.instance.snapshotDirPath, 'playlists.json'),
                    icon: Icons.insert_drive_file_outlined,
                    onTap: () => SnackBarUtil.showInfo(
                      context,
                      '快照文件随 data 目录一起搬走；删掉它只会丢离线歌单，不影响本地库',
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _syncSnapshot,
                    icon: const Icon(Icons.sync),
                    label: const Text('立即同步快照'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ---------------------------------------------------- 当前目录
          Text('当前目录', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_libraryRoots.isEmpty)
                    Text(
                      '尚未选择目录。不选也能用在线播放，只是不会优先命中本地文件。',
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                    )
                  else
                    ..._libraryRoots.map(
                      (path) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: InlineLink(
                                text: path,
                                icon: Icons.folder_open,
                                onTap: () => _replaceLibraryRoot(path),
                              ),
                            ),
                            IconButton(
                              tooltip: '移除',
                              onPressed: _busy ? null : () => _removeLibraryRoot(path),
                              icon: const Icon(Icons.remove_circle_outline, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '可以加多个目录，互不干扰；同一番号重复时，只保留修改日期最新的那份。'
                    '点蓝字可直接换成别的文件夹。',
                    style: TextStyle(fontSize: 12, height: 1.6, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : _addLibraryRoot,
                        icon: const Icon(Icons.add),
                        label: const Text('添加目录'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _rebuildIndex,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重新扫描索引'),
                      ),
                      if (_libraryRoots.isNotEmpty)
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  await LocalLibraryService.clearRootPath();
                                  if (!mounted) return;
                                  setState(() => _libraryRoots = const []);
                                  SnackBarUtil.showInfo(context, '已清空本地库目录');
                                },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('清空'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // ---------------------------------------------------- 本地封面
          Text('本地封面', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.image_outlined, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          '优先用作品文件夹里的图片做封面',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Switch(
                        value: _coverEnabled,
                        onChanged: _busy ? null : _toggleCover,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '扫描每个 RJ 作品目录里的图片，优先挑文件名带 cover / 表紙 / ジャケット / 封面 的；'
                    '特典、关系图、剧情介绍这类图会被降权。本地有合格图就用本地图，'
                    '覆盖 Kikoeru 已经抓下来的 DL 封面；本地没有合格图时才保留 DL 封面。',
                    style: TextStyle(fontSize: 12, height: 1.6, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _coverBusy ? null : _applyLocalCovers,
                    icon: _coverBusy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_mosaic_outlined),
                    label: const Text('立即扫描并应用本地封面（本地优先）'),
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
