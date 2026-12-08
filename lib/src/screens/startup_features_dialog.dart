import 'package:flutter/material.dart';

import 'lan_share_settings_screen.dart';
import 'local_library_settings_screen.dart';

/// 每次启动 FluH 时出现的功能总览。
///
/// 这里只负责「告诉用户有什么、去哪儿设置」，不再把首次使用引导塞进登录页。
/// 首次开启局域网的引导在 [LanShareSettingsScreen] 的开关里。
class StartupFeaturesDialog extends StatelessWidget {
  const StartupFeaturesDialog({super.key});

  static bool _shown = false;
  static bool _showing = false;

  /// 启动扫描弹窗要等这个引导关闭后再出现，避免两层弹窗叠在一起。
  static bool get isShowing => _showing;

  static Future<void> showOnce(BuildContext context) async {
    if (_shown || !context.mounted) return;
    _shown = true;
    _showing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (_) => const StartupFeaturesDialog(),
      );
    } finally {
      _showing = false;
    }
  }

  void _open(BuildContext dialogContext, Widget page) {
    final navigator = Navigator.of(dialogContext);
    navigator.pop();
    navigator.push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      title: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.graphic_eq, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('FluH 功能一览', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                  '这些服务可以现在设置，也可以之后在「设置」里改。',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FeatureRow(
                icon: Icons.video_library_outlined,
                title: '本地音声库',
                description: '把硬盘上的音声目录扫进本机库；播放在线作品时，本地已有的直接播本地文件。',
                onTap: () => _open(
                  context,
                  const LocalLibrarySettingsScreen(),
                ),
              ),
              const SizedBox(height: 10),
              _FeatureRow(
                icon: Icons.wifi_tethering,
                title: '局域网共享',
                description: '让手机 / 平板在同一 WiFi 下连到这台电脑的音声库；手机只遥控和播放，不复制文件。',
                onTap: () => _open(
                  context,
                  const LanShareSettingsScreen(),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('开始使用'),
        ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              TextButton(
                onPressed: onTap,
                child: const Text('去设置'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
