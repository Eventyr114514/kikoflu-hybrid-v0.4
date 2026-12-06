import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/lan_share_service.dart';
import '../services/local_source_service.dart';
import '../services/storage_service.dart';
import '../utils/snackbar_util.dart';
import '../widgets/settings_section.dart';

/// 设置 → 局域网共享 → 关于局域网。
///
/// 只解决「手机该填什么」：本机地址、手机端登录账号、连接步骤。
/// 真正对外提供服务的是随包的 Kikoeru（监听 0.0.0.0），这里不重复造服务。
class LanShareScreen extends StatefulWidget {
  const LanShareScreen({super.key});

  @override
  State<LanShareScreen> createState() => _LanShareScreenState();
}

class _LanShareScreenState extends State<LanShareScreen> {
  final TextEditingController _address = TextEditingController();
  late final TextEditingController _user;
  late final TextEditingController _pass;
  bool _detecting = false;
  bool _probing = false;
  bool _enabling = false;
  bool _savingAccount = false;
  bool _showPassword = false;
  bool _enabled = false;
  String? _probeResult;

  @override
  void initState() {
    super.initState();
    _enabled = LanShareService.instance.enabled;
    _user = TextEditingController(text: LocalSourceService.instance.username);
    _pass = TextEditingController(text: LocalSourceService.instance.password);
    // 打开本页就把本机地址填好，不用再点一次「一键识别」。
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoFill());
  }

  Future<void> _autoFill() async {
    final enabled = LanShareService.instance.enabled;
    if (mounted) setState(() => _enabled = enabled);
    final address = await LanShareService.instance.detectAddress();
    if (!mounted || address == null) return;
    setState(() => _address.text = address);
    // 局域网没开时只填地址，不发探测请求（那一定会失败）。
    if (enabled) await _probe();
  }

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _detect() async {
    if (_detecting) return;
    setState(() {
      _detecting = true;
      _probeResult = null;
    });
    try {
      final address = await LanShareService.instance.detectAddress();
      if (!mounted) return;
      if (address == null) {
        SnackBarUtil.showError(context, '没找到局域网 IPv4，确认电脑已连 WiFi/网线');
        return;
      }
      _address.text = address;
      if (!LanShareService.instance.enabled) {
        setState(() {
          _probeResult = '局域网共享还没开启；先在上方点「在这里开启局域网共享」，再来检测。';
        });
        return;
      }
      await _probe();
    } finally {
      if (mounted) setState(() => _detecting = false);
    }
  }

  Future<void> _probe() async {
    final raw = _address.text.trim();
    if (raw.isEmpty) return;
    if (!LanShareService.instance.enabled) {
      setState(() {
        _probing = false;
        _probeResult = '局域网共享还没开启；先在上方点「在这里开启局域网共享」，再来检测。';
      });
      return;
    }
    setState(() {
      _probing = true;
      _probeResult = null;
    });
    final ok = await LanShareService.instance.probe(raw);
    if (!mounted) return;
    setState(() {
      _probing = false;
      _probeResult = ok ? '服务已响应，这个地址可以用' : '连不上：服务没起来，或被防火墙拦了';
    });
  }

  /// 在本页直接开启：不再要求用户返回上一页找开关。
  ///
  /// 先把当前填写的账号验证一遍，避免把错误密码写进去；验证通过后写配置、
  /// 重启 Kikoeru、识别地址并立刻探测。这样「关了 → 想开 → 识别不到」
  /// 不会再形成死循环。
  Future<void> _enableLocalShare() async {
    if (_enabling) return;
    final user = _user.text.trim();
    final pass = _pass.text;
    if (user.isEmpty || pass.isEmpty) {
      SnackBarUtil.showError(context, '账号和密码都不能为空');
      return;
    }

    setState(() => _enabling = true);
    try {
      final started = await LocalSourceService.instance.ensureRunning();
      if (!mounted) return;
      if (!started) {
        SnackBarUtil.showError(context, '本地 Kikoeru 没起来，检查 Kikoeru 目录是否完整');
        return;
      }

      final canLogin = await LocalSourceService.instance.verifyCredentials(
        username: user,
        password: pass,
      );
      if (!mounted) return;
      if (!canLogin) {
        SnackBarUtil.showError(context, '这组账号登录不了本机 Kikoeru，请先确认账号密码');
        return;
      }

      await LocalSourceService.instance.configure(
        username: user,
        password: pass,
        adminUsername: user,
        adminPassword: pass,
      );
      await StorageService.setString('lan_setup_done', 'true');

      final ok = await LanShareService.instance.setEnabled(true);
      if (!mounted) return;
      if (!ok) {
        SnackBarUtil.showError(context, '写入服务配置失败，检查 Kikoeru 目录是否可写');
        return;
      }

      setState(() => _enabled = true);
      final address = await LanShareService.instance.detectAddress();
      if (!mounted) return;
      if (address == null) {
        SnackBarUtil.showError(context, '已开启，但没找到局域网地址（检查是否连着 WiFi）');
        return;
      }
      _address.text = address;
      await _probe();
      if (mounted) SnackBarUtil.showSuccess(context, '局域网共享已开启');
    } finally {
      if (mounted) setState(() => _enabling = false);
    }
  }

  Future<void> _saveAccount() async {
    if (_savingAccount) return;
    final user = _user.text.trim();
    final pass = _pass.text;
    if (user.isEmpty || pass.isEmpty) {
      SnackBarUtil.showError(context, '账号和密码都不能为空');
      return;
    }
    setState(() => _savingAccount = true);
    try {
      await LocalSourceService.instance.configure(
        username: user,
        password: pass,
        adminUsername: user,
        adminPassword: pass,
      );
      // 手动保存过账号，就不再弹「首次开启」的默认账号引导。
      await StorageService.setString('lan_setup_done', 'true');
      if (!mounted) return;
      SnackBarUtil.showSuccess(context, '已保存。可直接在上方开启局域网共享。');
    } finally {
      if (mounted) setState(() => _savingAccount = false);
    }
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    SnackBarUtil.showInfo(context, '已复制');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final muted = TextStyle(
      fontSize: 12,
      height: 1.7,
      color: scheme.onSurfaceVariant,
    );

    return SettingsSubpageScaffold(
      title: '关于局域网',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_enabled) ...[
            SettingsSectionCard(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.wifi_tethering_off, size: 18, color: scheme.error),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            '当前「局域网共享」是关闭的',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '可以先填账号、看地址；要真正让手机连进来，点下面的按钮直接开启，'
                      '不用再返回上一页找开关。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.7,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _enabling ? null : _enableLocalShare,
                        icon: _enabling
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.wifi_tethering, size: 18),
                        label: Text(_enabling ? '正在开启…' : '在这里开启局域网共享'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '局域网共享说明',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '这里的 Kikoeru 指「本机服务」，不是 one 站。one 站是公网上的一个 Kikoeru 站点；'
                    '本程序文件夹里那个 Kikoeru 是只属于这台电脑的私有站点，读的是你硬盘上的音声。'
                    '手机、平板或另一台电脑，在同一个局域网里连的就是这个私有站点：'
                    '看到同一份作品列表、听同一批文件，文件不复制、不上传，手机只是「遥控 + 播放」。'
                    '电脑关机或睡眠后就连不上。',
                    style: TextStyle(fontSize: 13, height: 1.7),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '手机端要做的操作：\n'
                    '1）手机和电脑连同一个 WiFi（或同一路由器下的网线）；\n'
                    '2）在手机端 KikoFlu 的登录页「服务器地址」里，填下面识别出的地址；\n'
                    '3）账号密码填下面这一组——它是这台电脑上 Kikoeru 的账号，'
                    '不是 Windows 开机账号，也不是 one 站账号；\n'
                    '4）电脑这边保持本机 Kikoeru 服务在跑（通常就是 FluH 开着），'
                    '并在「局域网共享」页把开关打开。',
                    style: TextStyle(fontSize: 13, height: 1.8),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '注意：地址跟网络走，换了 WiFi、重启路由器后可能变，重新点一次「一键识别」即可；'
                    '地址以 http:// 开头，冒号后面是端口号，不要漏。',
                    style: muted,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          Text('本机地址', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _address,
                          decoration: const InputDecoration(
                            labelText: '手机要填的服务器地址',
                            hintText: '点右侧「一键识别」，或手动输入 http://192.168.x.x:18891',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: FilledButton.tonalIcon(
                          onPressed: _detecting ? null : _detect,
                          icon: _detecting
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.wifi_find, size: 18),
                          label: const Text('一键识别'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _probing
                              ? '正在检查这个地址…'
                              : (_probeResult ?? '识别后会自动检查一次服务是否能通。'),
                          style: TextStyle(
                            fontSize: 12,
                            color: _probeResult == null
                                ? scheme.onSurfaceVariant
                                : ((_probeResult!.startsWith('服务已响应') ||
                                        _probeResult!.startsWith('局域网共享'))
                                    ? scheme.primary
                                    : scheme.error),
                          ),
                        ),
                      ),
                      if (_address.text.trim().isNotEmpty)
                        TextButton(
                          onPressed: () => _copy(_address.text.trim()),
                          child: const Text('复制地址'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          Text('手机端登录账号', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          SettingsSectionCard(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _user,
                    decoration: const InputDecoration(
                      labelText: '账号（全新安装默认 admin）',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pass,
                    obscureText: !_showPassword,
                    decoration: InputDecoration(
                      labelText: '密码（全新安装默认 admin）',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _showPassword ? '隐藏密码' : '显示密码',
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                        icon: Icon(
                          _showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 19,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        '默认状态：admin / admin',
                        style: muted,
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _copy(_user.text.trim()),
                        icon: const Icon(Icons.copy, size: 15),
                        label: const Text('复制账号'),
                      ),
                      TextButton.icon(
                        onPressed: () => _copy(_pass.text),
                        icon: const Icon(Icons.copy, size: 15),
                        label: const Text('复制密码'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '这组是电脑上登录本机 Kikoeru 用的账号；手机端填同一组即可。'
                    '如果已经改过密码，就在这里改成现在这组；保存后立刻生效。',
                    style: muted,
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: _savingAccount ? null : _saveAccount,
                      child: _savingAccount
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('保存账号'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          Text('连不上时先查这三样', style: textTheme.titleMedium),
          const SizedBox(height: 8),
          const SettingsSectionCard(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '• 手机和电脑是不是同一个 WiFi（手机用流量、或连了访客网络都不行）；\n'
                '• 「局域网共享」页的开关有没有打开、电脑上的 Kikoeru 是否在跑；\n'
                '• Windows 防火墙是否放行了这个端口（首次启动弹「允许访问」时要选专用网络）。',
                style: TextStyle(fontSize: 13, height: 1.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
