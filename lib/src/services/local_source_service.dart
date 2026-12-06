import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../services/log_service.dart';
import '../services/storage_service.dart';
import 'app_paths.dart';
import 'diag_log.dart';
import 'local_cover_service.dart';
import 'local_library_service.dart';

/// 本地音声库（Kikoeru）数据源。
///
/// 与 one 站并存的第二个数据源：局域网/本机直连，不依赖代理。
/// 负责：探活、登录拿 token、作品列表、作品详情、音轨、封面、串流地址、
/// 触发扫描（Engine.IO v3 轮询）、以及歌单/收藏的本地快照读写。
class LocalSourceService {
  LocalSourceService._();

  static final LocalSourceService instance = LocalSourceService._();

  static const String _kHost = 'local_source_host';
  static const String _kUser = 'local_source_user';
  static const String _kPass = 'local_source_pass';
  static const String _kAdminUser = 'local_source_admin_user';
  static const String _kAdminPass = 'local_source_admin_pass';

  static const String defaultHost = 'http://127.0.0.1:18891';

  /// 服务端默认端口；用户改过端口时以保存的 host 为准。
  static const int defaultPort = 18891;

  final _log = LogService.instance;

  Dio? _dio;
  String? _token;
  String? _adminToken;
  String? _resolvedHost;
  bool _ensuring = false;
  List<String>? _cachedCandidates;

  // ---------------------------------------------------------------- 配置

  /// 用户显式保存的地址（没有则为空）。
  String? get savedHost {
    final saved = StorageService.getString(_kHost)?.trim();
    if (saved == null || saved.isEmpty) return null;
    return _normalize(saved);
  }

  String get host => savedHost ?? defaultHost;

  /// 随包的 Kikoeru 目录（封面/配置/端口都在里面）。
  Directory? get kikoeruDir => AppPaths.kikoeruDir();

  /// 发布包内置的空库目录：`<程序目录>\library`。
  ///
  /// 只作为新用户的默认值；老用户已经有自己的入库目录时不会改它。
  String? get defaultLibraryPath {
    final dir = kikoeruDir;
    if (dir == null) return null;
    return p.join(dir.parent.path, 'library');
  }

  /// 服务端端口：便携版 port.txt > 已保存地址 > 默认值。
  int get port {
    // 启动脚本换过端口时，port.txt 是唯一可信来源；
    // 否则回环复核会用旧端口命中别的实例。
    final hint = portHint;
    if (hint != null) return hint;
    final saved = savedHost;
    if (saved == null) return defaultPort;
    final parsed = Uri.tryParse(saved);
    if (parsed != null && parsed.hasPort) return parsed.port;
    return defaultPort;
  }

  /// 便携版端口提示：`<exeDir>\Kikoeru\port.txt` 由启动脚本写入。
  ///
  /// 端口被别的程序占用时脚本会自动换一个能用的端口并写在这里，
  /// 客户端读它就能跟上，不需要用户改设置。找不到文件就返回 null。
  int? get portHint {
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final candidates = <String>[
        '${exeDir.path}\\Kikoeru\\port.txt',
        '${exeDir.parent.path}\\Kikoeru\\port.txt',
      ];
      for (final path in candidates) {
        final file = File(path);
        if (!file.existsSync()) continue;
        final value = int.tryParse(file.readAsStringSync().trim());
        if (value != null && value > 0 && value < 65536) return value;
      }
    } catch (_) {}
    return null;
  }

  String get username => StorageService.getString(_kUser) ?? 'admin';
  String get password => StorageService.getString(_kPass) ?? 'admin';
  String get adminUsername =>
      StorageService.getString(_kAdminUser) ?? 'admin';
  String get adminPassword =>
      StorageService.getString(_kAdminPass) ?? 'admin';

  Future<void> configure({
    String? host,
    String? username,
    String? password,
    String? adminUsername,
    String? adminPassword,
  }) async {
    if (host != null) {
      await StorageService.setString(_kHost, _normalize(host));
      _resolvedHost = null;
      _cachedCandidates = null;
      _token = null;
      _adminToken = null;
      _dio = null;
    }
    if (username != null || password != null) {
      _token = null;
      _dio = null;
    }
    if (adminUsername != null || adminPassword != null) {
      _adminToken = null;
      _dio = null;
    }
    if (username != null) await StorageService.setString(_kUser, username);
    if (password != null) await StorageService.setString(_kPass, password);
    if (adminUsername != null) {
      await StorageService.setString(_kAdminUser, adminUsername);
    }
    if (adminPassword != null) {
      await StorageService.setString(_kAdminPass, adminPassword);
    }
  }

  /// 用当前账号试探一次本机服务，供「首次开启局域网」判断默认
  /// admin/admin 是否还能登录（老机器上可能已经改过密码）。
  Future<bool> verifyCredentials({String? username, String? password}) async {
    final base = await resolveHost();
    if (base == null) return false;
    final user = username ?? this.username;
    final pass = password ?? this.password;
    final token = await _login(base, user, pass);
    return token != null;
  }

  String _normalize(String value) {    var v = value.trim();
    if (!v.startsWith('http://') && !v.startsWith('https://')) {
      v = 'http://$v';
    }
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v;
  }

  /// 探测顺序：用户保存的地址 → 本机回环 → 本机所有网卡的局域网地址。
  Future<List<String>> _discoverCandidates() async {
    final list = <String>[];
    void add(String value) {
      final normalized = _normalize(value);
      if (!list.contains(normalized)) list.add(normalized);
    }

    final saved = savedHost;
    if (saved != null) add(saved);
    // 端口以「便携版 port.txt」为准，其次才是保存地址/默认端口。
    final effectivePort = portHint ?? port;
    add('http://127.0.0.1:$effectivePort');
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.isLoopback) continue;
          // 169.254.x.x 是没拿到 DHCP 的自动地址，虚拟网卡也常落在这里。
          if (address.address.startsWith('169.254.')) continue;
          add('http://${address.address}:$effectivePort');
        }
      }
    } catch (e) {
      _log.captureOutput('[LocalSource] 枚举网卡失败: $e');
    }
    return list;
  }

  Dio get _client {
    return _dio ??= Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(seconds: 20),
      validateStatus: (_) => true,
    ));
  }

  // ---------------------------------------------------------------- 探活

  /// 连不上必须立刻放手：枚举到的虚拟网卡（Hyper-V/VirtualBox 之类）
  /// 发出去的 SYN 永远没回应，若不主动关闭 socket，连接会挂在 SYN_SENT 很久。
  Future<bool> probe([String? baseUrl]) async {
    final base = baseUrl ?? host;
    final client = HttpClient()..connectionTimeout = const Duration(milliseconds: 900);
    try {
      final request = await client.getUrl(Uri.parse('$base/api/health'));
      final response =
          await request.close().timeout(const Duration(milliseconds: 1600));
      await response.drain<void>();
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// 当前可用的本地源地址；全部不通时返回 null。
  ///
  /// 分两轮：先探「保存地址 + 回环」，这两类通就立刻返回（服务跟客户端跑在同一台机器
  /// 上是默认部署形态）；只有它们都不通，才去碰各网卡地址——枚举出来的虚拟网卡
  /// （虚拟网卡、已拔线的网卡）发出去的 SYN 没人应答，只能等超时，代价很高。
  Future<String?> resolveHost() async {
    if (_resolvedHost != null && await probe(_resolvedHost)) {
      return _resolvedHost;
    }
    final candidates = _cachedCandidates ??= await _discoverCandidates();
    final saved = savedHost;
    final hintPort = portHint;
    DiagLog.add('[local] portHint=$hintPort saved=$saved');
    final firstRound = <String>[
      // 便携版脚本换过端口时，port.txt 比用户旧设置更可信，排最前。
      if (hintPort != null) 'http://127.0.0.1:$hintPort',
      if (saved != null && saved != 'http://127.0.0.1:$hintPort') saved,
      'http://127.0.0.1:$port',
    ];
    final secondRound =
        candidates.where((c) => !firstRound.contains(c)).toList();

    var hit = await _firstReachable(firstRound);
    hit ??= await _firstReachable(secondRound);
    if (hit == null) {
      DiagLog.add('[local] 未命中，候选=$candidates');
      return null;
    }
    // 同一台机器上有 VPN / 虚拟网卡时，可能先被网卡地址命中；
    // 回环最稳（不受网卡切换、防火墙「专用/公用」影响），能通就换回来。
    final loopback = 'http://127.0.0.1:$port';
    if (hit != loopback && await probe(loopback)) {
      hit = loopback;
    }
    _resolvedHost = hit;
    _log.captureOutput('[LocalSource] 命中本地服务: $hit');
    DiagLog.add('[local] 命中 $hit');
    return hit;
  }

  Future<String?> _firstReachable(List<String> candidates) async {
    if (candidates.isEmpty) return null;
    final results = await Future.wait(
      candidates.map((candidate) async => (candidate, await probe(candidate))),
    );
    for (final result in results) {
      if (result.$2) return result.$1;
    }
    return null;
  }

  /// 服务没起时尝试拉起（仅 Windows，调用 Kikoeru 目录下的 ensure 脚本）。
  Future<bool> ensureRunning() async {
    if (await resolveHost() != null) return true;
    if (!Platform.isWindows || _ensuring) return false;
    _ensuring = true;
    try {
      final bat = _resolveEnsureScript();
      if (bat == null) {
        _log.captureOutput('[LocalSource] 未找到 ensure_kikoeru.bat');
        return false;
      }
      _log.captureOutput('[LocalSource] 拉起本地服务: $bat');
      await Process.start(
        'cmd',
        ['/c', bat],
        runInShell: true,
        mode: ProcessStartMode.detached,
      );
      for (var i = 0; i < 24; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (await resolveHost() != null) return true;
      }
      return false;
    } catch (e) {
      _log.captureOutput('[LocalSource] 拉起失败: $e');
      return false;
    } finally {
      _ensuring = false;
    }
  }

  /// 依次尝试：用户配置 → 程序同级的 Kikoeru 目录 → 上一级的 Kikoeru 目录 → 开发机旧路径。
  /// V0.3 会把「解压即用」的目录结构固定成前两种，方便别人安装。
  String? _resolveEnsureScript() {
    final configured = StorageService.getString('local_source_ensure_bat');
    final exeDir = File(Platform.resolvedExecutable).parent;
    final candidates = <String>[
      if (configured != null && configured.isNotEmpty) configured,
      '${exeDir.path}\\Kikoeru\\ensure_kikoeru.bat',
      '${exeDir.parent.path}\\Kikoeru\\ensure_kikoeru.bat',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  // ---------------------------------------------------------------- 登录

  Future<String?> _login(String base, String name, String pass) async {
    try {
      final r = await _client.post<String>(
        '$base/api/auth/me',
        data: jsonEncode({'name': name, 'password': pass}),
        options: Options(
          contentType: 'application/json; charset=utf-8',
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) return null;
      final map = jsonDecode(r.data ?? '{}');
      if (map is Map && map['token'] is String) return map['token'] as String;
      return null;
    } catch (e) {
      _log.captureOutput('[LocalSource] 登录失败: $e');
      return null;
    }
  }

  Future<String?> ensureToken() async {
    final base = await resolveHost();
    if (base == null) return null;
    if (_token != null) return _token;
    _token = await _login(base, username, password);
    if (_token == null) DiagLog.add('[local] 登录失败 user=$username base=$base');
    return _token;
  }

  Future<String?> ensureAdminToken() async {
    final base = await resolveHost();
    if (base == null) return null;
    if (_adminToken != null) return _adminToken;
    _adminToken = await _login(base, adminUsername, adminPassword);
    return _adminToken;
  }

  Map<String, String> _authHeader(String? token) =>
      token == null ? {} : {'Authorization': 'Bearer $token'};

  // ---------------------------------------------------------------- 数据

  /// 返回与 one 站 `/api/works` 相同结构：{works: [...], pagination: {...}}
  Future<Map<String, dynamic>?> fetchWorks({
    int page = 1,
    int pageSize = 40,
    String order = 'release',
    String sort = 'desc',
  }) async {
    var base = await resolveHost();
    if (base == null) {
      // 服务没起（用户直接双击 exe、没走启动脚本）时自己拉一次，
      // 这样「解压即用」在别人机器上也成立。
      DiagLog.add('[local] 未探到服务，尝试拉起');
      if (await ensureRunning()) base = await resolveHost();
    }
    if (base == null) return null;
    final token = await ensureToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/works',
        queryParameters: {
          'page': page,
          'pageSize': pageSize,
          'order': order,
          'sort': sort,
        },
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) {
        _log.captureOutput('[LocalSource] works ${r.statusCode}');
        DiagLog.add('[local] works HTTP ${r.statusCode}');
        return null;
      }
      final data = jsonDecode(r.data ?? '{}');
      if (data is Map<String, dynamic>) {
        final count = (data['works'] as List<dynamic>?)?.length ?? 0;
        DiagLog.add('[local] works p$page -> $count 条 ($base)');
        return data;
      }
      return null;
    } catch (e) {
      _log.captureOutput('[LocalSource] fetchWorks 失败: $e');
      DiagLog.add('[local] works 异常: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> getWork(int workId) async {
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/work/$workId',
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.data ?? '{}');
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<dynamic>?> getTracks(int workId) async {
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/tracks/$workId',
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.data ?? '[]');
      return data is List ? data : null;
    } catch (_) {
      return null;
    }
  }

  String? get resolvedBase => _resolvedHost;

  /// 当前有效的登录 token（未登录时为 null）
  String? get token => _token;

  String coverUrl(int workId) {
    final base = _resolvedHost ?? host;
    final token = _token;
    if (token == null) return '$base/api/cover/$workId';
    return '$base/api/cover/$workId?token=$token';
  }

  String? streamUrl(String hash) {
    final base = _resolvedHost;
    final token = _token;
    if (base == null || token == null) return null;
    return '$base/api/media/stream/$hash?token=$token';
  }

  // ------------------------------------------------------------ 触发扫描

  /// 通过 Engine.IO v3 轮询向服务端发 PERFORM_SCAN。
  /// 需要 admin 账号（服务端硬编码限制）。
  Future<bool> triggerScan({List<String> rootFolders = const []}) async {
    final base = await resolveHost();
    if (base == null) return false;
    final token = await ensureAdminToken();
    if (token == null) {
      _log.captureOutput('[LocalSource] 无 admin token，无法触发扫描');
      return false;
    }

    final httpBase = '$base/socket.io/?EIO=3&transport=polling';
    try {
      final open = await _client.get<String>(
        httpBase,
        queryParameters: {'auth_token': token},
        options: Options(responseType: ResponseType.plain),
      );
      if (open.statusCode != 200) return false;
      final raw = open.data ?? '';
      final start = raw.indexOf('{');
      final sid = start >= 0
          ? (jsonDecode(raw.substring(start)) as Map)['sid'] as String?
          : null;
      if (sid == null) return false;

      final pollUrl = '$httpBase&sid=$sid';

      // 先连命名空间，再发扫描事件；EIO=3 负载格式为 <长度>:<包>
      final packets = <String>[
        '40',
        '42${jsonEncode(['PERFORM_SCAN', {'rootFolders': rootFolders}])}',
      ];
      final body = packets.map((p) => '${utf8.encode(p).length}:$p').join();

      final post = await _client.post<String>(
        pollUrl,
        data: body,
        options: Options(
          contentType: 'text/plain;charset=UTF-8',
          responseType: ResponseType.plain,
        ),
      );
      if (post.statusCode != 200) return false;

      _log.captureOutput('[LocalSource] 已发送 PERFORM_SCAN sid=$sid');
      return true;
    } catch (e) {
      _log.captureOutput('[LocalSource] 触发扫描失败: $e');
      return false;
    }
  }

  // -------------------------------------------------- 服务端扫描根目录

  /// 找到服务端的 config.json：程序同级 Kikoeru → 上一级 Kikoeru。
  File? serverConfigFile() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final candidates = <String>[
      '${exeDir.path}\\Kikoeru\\config\\config.json',
      '${exeDir.parent.path}\\Kikoeru\\config\\config.json',
    ];
    for (final path in candidates) {
      final file = File(path);
      if (file.existsSync()) return file;
    }
    return null;
  }

  /// 服务端当前配置的扫描根目录（rootFolders 里的 path）。
  List<String> readScanRoots() {
    final file = serverConfigFile();
    if (file == null) return const [];
    try {
      final data = jsonDecode(file.readAsStringSync());
      if (data is! Map<String, dynamic>) return const [];
      final roots = data['rootFolders'] as List<dynamic>? ?? const [];
      return roots
          .whereType<Map<String, dynamic>>()
          .map((root) => (root['path'] as String? ?? '').trim())
          .where((path) => path.isNotEmpty)
          .toList();
    } catch (e) {
      DiagLog.add('[config] 读取 rootFolders 失败: $e');
      return const [];
    }
  }

  /// 写入扫描根目录；只改 rootFolders，其它字段原样保留（含注释以外的结构）。
  Future<bool> writeScanRoots(List<String> paths) async {
    final file = serverConfigFile();
    if (file == null) {
      DiagLog.add('[config] 找不到 config.json');
      return false;
    }
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map<String, dynamic>) return false;
      raw['rootFolders'] = paths
          .map((path) => {
                'name': _friendlyRootName(path),
                'type': 'local',
                'path': path,
              })
          .toList();
      final encoder = const JsonEncoder.withIndent('  ');
      file.writeAsStringSync(encoder.convert(raw));
      DiagLog.add('[config] rootFolders 已写入: $paths');
      return true;
    } catch (e) {
      DiagLog.add('[config] 写入 rootFolders 失败: $e');
      return false;
    }
  }

  String _friendlyRootName(String path) {
    final normalized = path.replaceAll('/', '\\');
    final parts = normalized.split('\\').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return path;
    return parts.last;
  }

  // ------------------------------------------------------------ 局域网开关

  /// 当前是否允许别的设备连进来（= 不是「只允许本机」）。
  bool get lanAccessEnabled {
    final file = serverConfigFile();
    if (file == null) return false;
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map<String, dynamic>) return false;
      return raw['blockRemoteConnection'] != true;
    } catch (_) {
      return false;
    }
  }

  /// 开关局域网访问：只改 `blockRemoteConnection`，需要时重启服务生效。
  ///
  /// 关掉时服务只监听本机，手机连不进来；这个开关要重启服务才会生效。
  /// 当前实现会结束所有 kikoeru-express.exe 再按原方式拉起，多个 FluH
  /// 目录同时开时请注意：切换会连带影响别的实例。
  Future<bool> setLanAccess(bool enabled) async {
    final file = serverConfigFile();
    if (file == null) {
      DiagLog.add('[lan] 找不到 config.json');
      return false;
    }
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map<String, dynamic>) return false;
      final current = raw['blockRemoteConnection'] != true;
      raw['blockRemoteConnection'] = !enabled;
      final encoder = const JsonEncoder.withIndent('    ');
      file.writeAsStringSync(encoder.convert(raw));
      DiagLog.add('[lan] blockRemoteConnection=${!enabled} restart=${current != enabled}');
      if (current == enabled) return true;
      return restartServer();
    } catch (e) {
      DiagLog.add('[lan] 写配置失败: $e');
      return false;
    }
  }

  /// 改完配置要重启服务才生效：先杀进程，再按原方式拉起。
  Future<bool> restartServer() async {
    try {
      await Process.run('taskkill', ['/IM', 'kikoeru-express.exe', '/F']);
    } catch (_) {}
    await Future<void>.delayed(const Duration(seconds: 2));
    _resolvedHost = null;
    _cachedCandidates = null;
    _token = null;
    _adminToken = null;
    final ok = await ensureRunning();
    DiagLog.add('[config] 重启服务: $ok');
    return ok;
  }

  /// 启动时扫一次库：只扫一次，不做常驻监听（用户明确要求）。  ///
  /// 做法：先记下当前作品总数 → 触发服务端扫描 → 每 2 秒看总数有没有涨，
  /// 涨了就把「本次新增 X 部」交给界面弹提示；最多等 60 秒。
  /// 同一次进程内只跑一次，重进页面不会重复扫。
  static bool _startupScanStarted = false;

  Future<int> scanOnceForNewWorks({bool force = false}) async {
    if (_startupScanStarted && !force) return 0;
    _startupScanStarted = true;
    final before = await worksTotalCount();
    if (before <= 0) {
      DiagLog.add('[scan] 拿不到库总数，跳过启动扫描');
      return 0;
    }

    final roots = readScanRoots();
    var beforeCodes = <String>{};
    if (LocalCoverService.enabled) {
      try {
        beforeCodes =
            (await LocalLibraryService.workDirSnapshot(roots: roots)).keys.toSet();
        // 启动扫描前先补「完全没有封面」的作品；已有 DL 封面的等扫描后
        // 按新增作品再覆盖，避免每次启动都把整库 1000 多部重扫一遍。
        final cover = await LocalCoverService.applyForRoots(roots);
        if (cover.applied > 0) {
          DiagLog.add('[scan] 本地封面已补 ${cover.applied} 部');
        }
      } catch (e) {
        DiagLog.add('[scan] 本地封面扫描失败: $e');
      }
    }
    if (!await triggerScan()) {
      DiagLog.add('[scan] 触发扫描失败，跳过');
      return 0;
    }
    DiagLog.add('[scan] 已触发启动扫描，当前 $before 部');
    // 先给服务端 3 秒进队列，再边看总数边看队列：队列空了就收工，
    // 不为了「等一个不会出现的新增」空转满一分钟。
    var idleTicks = 0;
    var added = 0;
    final startedAt = DateTime.now();
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final now = await worksTotalCount();
      if (now > before) {
        added = now - before;
        DiagLog.add('[scan] 新增 $added 部，总计 $now');
      }
      final queue = await scanQueue();
      final busy = queue?['busy'] as bool? ?? true;
      final queueLength = queue?['queueLength'] as int? ?? 1;
      final settled = DateTime.now().difference(startedAt).inSeconds >= 8;
      if (settled && !busy && queueLength == 0) {
        idleTicks++;
        if (idleTicks >= 2) break;
      } else {
        idleTicks = 0;
      }
    }
    final after = await worksTotalCount();
    if (after > before) added = after - before;
    if (added > 0) {
      DiagLog.add('[scan] 新增 $added 部，总计 $after');
    } else {
      DiagLog.add('[scan] 扫描结束，无新增');
    }

    // 关键：本地封面优先。服务端扫描时若已经抓了 DL 封面，这里按
    // 「本次新增的番号」用本地合格图覆盖它；本地没有合格图才保留 DL。
    if (added > 0 && LocalCoverService.enabled && beforeCodes.isNotEmpty) {
      try {
        LocalLibraryService.invalidateCache();
        final afterCodes =
            (await LocalLibraryService.workDirSnapshot(roots: roots)).keys.toSet();
        final newCodes = afterCodes.difference(beforeCodes);
        if (newCodes.isNotEmpty) {
          final cover = await LocalCoverService.applyForRoots(
            roots,
            overwrite: true,
            onlyCodes: newCodes,
          );
          DiagLog.add(
            '[scan] 新增作品本地封面 applied=${cover.applied} '
            'notFound=${cover.notFound}',
          );
        }
      } catch (e) {
        DiagLog.add('[scan] 新增作品本地封面失败: $e');
      }
    }
    return added;
  }

  Future<int> worksTotalCount() async {
    final data = await fetchWorks(page: 1, pageSize: 1);
    final pagination = data?['pagination'] as Map<String, dynamic>?;
    return pagination?['totalCount'] as int? ?? -1;
  }

  Future<Map<String, dynamic>?> scanQueue() async {
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureAdminToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/scan/work-queue',
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.data ?? '{}');
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------- 本地快照

  String _snapshotPath(String name) {
    final dir = Directory(_snapshotDir());
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return '${dir.path}${Platform.pathSeparator}$name.json';
  }

  /// 快照目录：跟程序数据放在一起（exe\data\snapshots），
  /// 只有在 AppPaths 还没初始化时才退回 AppData。
  String _snapshotDir() {
    final root = AppPaths.dataRootOrNull;
    if (root != null) return p.join(root.path, 'snapshots');
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '.';
      return '$appData\\com.meteor\\KikoFlu\\snapshots';
    }
    final home = Platform.environment['HOME'] ?? '.';
    return '$home/.local/share/KikoFlu/snapshots';
  }

  /// 供设置页显示「快照文件在哪儿」。
  String get snapshotDirPath => _snapshotDir();

  Future<void> writeSnapshot(String name, Object? data) async {
    try {
      final f = File(_snapshotPath(name));
      await f.writeAsString(jsonEncode({
        'savedAt': DateTime.now().toIso8601String(),
        'data': data,
      }));
    } catch (e) {
      _log.captureOutput('[LocalSource] 写快照失败 $name: $e');
    }
  }

  Future<dynamic> readSnapshot(String name) async {
    try {
      final f = File(_snapshotPath(name));
      if (!await f.exists()) return null;
      final map = jsonDecode(await f.readAsString());
      if (map is Map) return map['data'];
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 快照写入时间，用于在界面上标注「离线快照 · 保存于 …」
  Future<DateTime?> snapshotSavedAt(String name) async {
    try {
      final f = File(_snapshotPath(name));
      if (!await f.exists()) return null;
      final map = jsonDecode(await f.readAsString());
      if (map is Map && map['savedAt'] is String) {
        return DateTime.tryParse(map['savedAt'] as String);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  void invalidate() {
    _token = null;
    _adminToken = null;
    _resolvedHost = null;
    _cachedCandidates = null;
  }
}
