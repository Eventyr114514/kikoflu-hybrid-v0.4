import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/lan_share_service.dart';
import '../services/local_source_service.dart';
import '../services/storage_service.dart';
import '../utils/snackbar_util.dart';
import '../widgets/settings_section.dart';
import 'lan_share_screen.dart';

/// 设置 → 局域网共享。
///
/// 开关放在设置根层，不再藏在「本地音声库」里面。
/// 首次打开时先问一次：用默认 admin/admin 自动配置，还是自己进详情页操作。
class LanShareSettingsScreen extends StatefulWidget {
  const LanShareSettingsScreen({super.key});

  @override
  State<LanShareSettingsScreen> createState() => _LanShareSettingsScreenState();
}

class _LanShareSettingsScreenState extends State<LanShareSettingsScreen> {
  bool _enabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _enabled = LanShareService.instance.enabled;
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;

    if (!value) {
      setState(() => _busy = true);
      try {
        final ok = await LanShareService.instance.setEnabled(false);
        if (!mounted) return;
        if (!ok) {
          SnackBarUtil.showError(context, '写入服务配置失败，检查 Kikoeru 目录是否可写');
          return;
        }
        setState(() => _enabled = false);
        SnackBarUtil.showInfo(context, '已关闭：其他设备不能再连进来');
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }

    final setupDone = StorageService.getString('lan_setup_done') == 'true';
    if (!setupDone) {
      final choice = await _showFirstEnableDialog();
      if (!mounted || choice == null) return;
      if (choice == 'manual') {
        await _openAbout();
        return;
      }

      // 先确认本机服务能起来，并确认 admin/admin 真的能登录。
      // 老机器可能已经改过密码，这时不要把错误账号写进去。
      await LocalSourceService.instance.ensureRunning();
      final canUseDefault = await LocalSourceService.instance
          .verifyCredentials(username: 'admin', password: 'admin');
      if (!mounted) return;
      if (!canUseDefault) {
        await _showDefaultLoginFailedDialog();
        if (!mounted) return;
        await _openAbout();
        return;
      }
      await LocalSourceService.instance.configure(
        username: 'admin',
        password: 'admin',
        adminUsername: 'admin',
        adminPassword: 'admin',
      );
    }

    setState(() => _busy = true);
    try {
      final ok = await LanShareService.instance.setEnabled(true);
      if (!mounted) return;
      if (!ok) {
        SnackBarUtil.showError(context, '写入服务配置失败，检查 Kikoeru 目录是否可写');
        return;
      }
      await StorageService.setString('lan_setup_done', 'true');
      if (!mounted) return;
      setState(() => _enabled = true);

      final address = await LanShareService.instance.detectAddress();
      if (!mounted) return;
      if (address == null) {
        SnackBarUtil.showError(context, '已开启，但没找到局域网地址（检查是否连着 WiFi）');
        return;
      }
      await _showAddressDialog(address);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAbout() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LanShareScreen()),
    );
    if (!mounted) return;
    setState(() => _enabled = LanShareService.instance.enabled);
  }

  Future<String?> _showFirstEnableDialog() {
    final scheme = Theme.of(context).colorScheme;
    final port = LocalSourceService.instance.port;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.wifi_tethering, size: 22),
            SizedBox(width: 8),
            Text('首次开启局域网'),
          ],
        ),
        content: SizedBox(
          width: 540,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '目前还没有设置手机端账号和端口。开启后默认使用下面这组；'
                '之后可以随时在「关于局域网」里修改。',
                style: TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    _kv('账号', 'admin'),
                    const SizedBox(height: 8),
                    _kv('密码', 'admin'),
                    const SizedBox(height: 8),
                    _kv('端口', '$port'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '「是」会自动识别本机地址并填入 admin / admin；'
                '「自行操作」会跳到「关于局域网」，由你自己填账号密码。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.7,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('manual'),
            child: const Text('自行操作'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('default'),
            child: const Text('是，使用默认账号'),
          ),
        ],
      ),
    );
  }

  Widget _kv(String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Future<void> _showDefaultLoginFailedDialog() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('默认账号登录失败'),
        content: const Text(
          '本机 Kikoeru 的 admin 密码可能已经改过，不能直接用 admin/admin。\n\n'
          '已为你打开「关于局域网」，请在「手机端登录账号」里填写现在这组账号密码，'
          '保存后返回本页再打开开关。',
          style: TextStyle(fontSize: 13, height: 1.7),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('去填写'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddressDialog(String address) {
    final scheme = Theme.of(context).colorScheme;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('局域网已开启'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('手机端在同一 WiFi 下，服务器地址填：'),
              const SizedBox(height: 8),
              SelectableText(
                address,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '账号密码默认 admin / admin，也可以在「关于局域网」里改成你自己的。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.7,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.start,
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: address));
              if (dialogContext.mounted) {
                SnackBarUtil.showInfo(dialogContext, '地址已复制');
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('复制地址'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await _openAbout();
            },
            child: const Text('查看连接步骤'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSubpageScaffold(
      title: '局域网共享',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsSectionList(
            children: [
              SettingsSwitchTile(
                icon: Icons.wifi_tethering,
                title: '开启局域网',
                subtitle: _enabled
                    ? '已开启：手机 / 平板可在同一 WiFi 下连接'
                    : '允许手机 / 平板在同一 WiFi 下连到这台电脑的本地音声库',
                value: _enabled,
                onChanged: _busy ? null : _toggle,
                enabled: !_busy,
              ),
              SettingsNavigationTile(
                icon: Icons.help_outline,
                title: '关于局域网',
                subtitle: '本机地址、手机端账号密码、连接步骤',
                onTap: _openAbout,
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsInfoCard(
            icon: Icons.info_outline,
            child: Text(
              '这里共享的是随包的「本机 Kikoeru」，不是 one 站。'
              '手机看到的是这台电脑硬盘上的同一份库，文件不复制、不上传；'
              '电脑关机或睡眠后就连不上。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.7,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
