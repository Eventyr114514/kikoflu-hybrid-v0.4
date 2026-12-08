import 'dart:io';

import 'local_source_service.dart';

/// 局域网共享的小工具：找本机 IPv4、拼地址、探活、开关服务端访问。
///
/// 注意：手机端连的是「本机 Kikoeru 服务」，账号也是这个服务自己的账号，
/// 不是 Windows 开机账号，也不是 one 站账号。这里只负责地址与开关，
/// 不碰系统防火墙（那一步需要管理员，交给安装/启动脚本处理）。
class LanShareService {
  LanShareService._();

  static final LanShareService instance = LanShareService._();

  bool get enabled => LocalSourceService.instance.lanAccessEnabled;

  Future<bool> setEnabled(bool value) =>
      LocalSourceService.instance.setLanAccess(value);

  /// 选出最像「家里 WiFi」的那个 IPv4：192.168 > 10 > 172.16-31，
  /// 跳过回环/链路本地/Clash 假 IP/Radmin VPN。
  Future<String?> pickIpv4() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final candidates = <String>[];
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        final ip = address.address;
        if (ip.startsWith('169.254.') ||
            ip.startsWith('127.') ||
            ip.startsWith('198.18.') ||
            ip.startsWith('198.19.') ||
            ip.startsWith('100.64.')) {
          continue;
        }
        candidates.add(ip);
      }
    }
    if (candidates.isEmpty) return null;

    int score(String ip) {
      if (ip.startsWith('192.168.')) return 100;
      if (ip.startsWith('10.')) return 90;
      if (RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(ip)) return 80;
      if (ip.startsWith('26.')) return 10; // Radmin VPN 常用段
      return 20;
    }

    candidates.sort((a, b) => score(b).compareTo(score(a)));
    return candidates.first;
  }

  /// 本机地址（带端口），例如 http://192.168.2.12:18891。
  Future<String?> detectAddress() async {
    final ip = await pickIpv4();
    if (ip == null) return null;
    return 'http://$ip:${LocalSourceService.instance.port}';
  }

  /// 用局域网地址请求 /api/health：
  /// 通了说明服务确实监听了局域网，手机连不上就只剩防火墙/路由器隔离。
  Future<bool> probe(String address) async {
    final raw = address.trim();
    if (raw.isEmpty) return false;
    final base = raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.getUrl(Uri.parse('$base/api/health'));
      final response = await request.close().timeout(const Duration(seconds: 4));
      await response.drain<void>();
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
