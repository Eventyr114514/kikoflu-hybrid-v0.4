import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../models/library_scan.dart';
import '../services/log_service.dart';
import '../services/proxy_config.dart';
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
  ///
  /// Kikoeru 的 pageSize 由服务端 config.json 决定，会忽略请求里的 pageSize。
  /// 首页设置允许 20/40/60/100，所以这里按服务端实际 pageSize 取多页，
  /// 再切出调用方要的那一页，保证“每页显示 N 条”不是只改了个标签。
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

    final requestedPage = math.max(1, page);
    final requestedPageSize = math.max(1, pageSize);
    final startItem = (requestedPage - 1) * requestedPageSize;

    // Kikoeru 当前默认 12；先用它估算起始服务端页，再以响应里的
    // pagination.pageSize 为准重算。这样以后服务端改 pageSize 也不会错位。
    const assumedServerPageSize = 12;
    var serverPageSize = assumedServerPageSize;
    var startServerPage = startItem ~/ serverPageSize + 1;
    var firstPage = await _fetchWorkPage(
      base: base,
      token: token,
      serverPage: startServerPage,
      requestedPageSize: requestedPageSize,
      order: order,
      sort: sort,
    );
    if (firstPage == null) return null;

    final firstPagination = firstPage['pagination'] as Map<String, dynamic>?;
    final reportedPageSize = _readOptionalInt(firstPagination?['pageSize']);
    if (reportedPageSize != null && reportedPageSize > 0) {
      serverPageSize = reportedPageSize;
    }

    final totalCount =
        _readOptionalInt(firstPagination?['totalCount']) ??
            (firstPage['works'] as List<dynamic>? ?? const []).length;
    final maxServerPage = math.max(
      1,
      (totalCount + serverPageSize - 1) ~/ serverPageSize,
    );
    final recalculatedStart = startItem ~/ serverPageSize + 1;
    if (recalculatedStart != startServerPage) {
      startServerPage = recalculatedStart;
      firstPage = await _fetchWorkPage(
        base: base,
        token: token,
        serverPage: startServerPage,
        requestedPageSize: requestedPageSize,
        order: order,
        sort: sort,
      );
      if (firstPage == null) return null;
    }

    // 请求页已经超过总页数：不再打服务端，直接返回空页。
    if (startServerPage > maxServerPage) {
      return {
        'works': const <dynamic>[],
        'pagination': {
          'currentPage': requestedPage,
          'pageSize': requestedPageSize,
          'totalCount': totalCount,
        },
      };
    }

    final endServerPage = math.min(
      maxServerPage,
      ((startItem + requestedPageSize - 1) ~/ serverPageSize) + 1,
    );

    final pages = <int, Map<String, dynamic>>{startServerPage: firstPage};
    if (endServerPage > startServerPage) {
      final remainingPages = <int>[
        for (var p = startServerPage + 1; p <= endServerPage; p++) p,
      ];
      final remaining = await Future.wait(
        remainingPages.map(
          (p) => _fetchWorkPage(
            base: base!,
            token: token,
            serverPage: p,
            requestedPageSize: requestedPageSize,
            order: order,
            sort: sort,
          ),
        ),
      );
      for (var i = 0; i < remainingPages.length; i++) {
        final data = remaining[i];
        if (data == null) return null;
        pages[remainingPages[i]] = data;
      }
    }

    final allWorks = <dynamic>[];
    for (var p = startServerPage; p <= endServerPage; p++) {
      allWorks.addAll(pages[p]?['works'] as List<dynamic>? ?? const []);
    }
    final combinedStartItem = (startServerPage - 1) * serverPageSize;
    final sliceStart = math.max(0, startItem - combinedStartItem);
    final sliceEnd = math.min(
      allWorks.length,
      sliceStart + requestedPageSize,
    );
    final sliced = sliceStart >= allWorks.length
        ? const <dynamic>[]
        : allWorks.sublist(sliceStart, sliceEnd);

    DiagLog.add(
      '[local] works p$requestedPage -> ${sliced.length} 条 '
      '(请求 $requestedPageSize/页, 服务端 $serverPageSize/页, '
      'server p$startServerPage-$endServerPage, 总 $totalCount)',
    );
    return {
      'works': sliced,
      'pagination': {
        'currentPage': requestedPage,
        'pageSize': requestedPageSize,
        'totalCount': totalCount,
      },
    };
  }

  Future<Map<String, dynamic>?> _fetchWorkPage({
    required String base,
    required String token,
    required int serverPage,
    required int requestedPageSize,
    required String order,
    required String sort,
  }) async {
    try {
      final r = await _client.get<String>(
        '$base/api/works',
        queryParameters: {
          'page': serverPage,
          'pageSize': requestedPageSize,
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
        DiagLog.add('[local] works HTTP ${r.statusCode} serverPage=$serverPage');
        return null;
      }
      final data = jsonDecode(r.data ?? '{}');
      if (data is Map<String, dynamic>) {
        final count = (data['works'] as List<dynamic>?)?.length ?? 0;
        DiagLog.add('[local] works server p$serverPage -> $count 条 ($base)');
        return data;
      }
      return null;
    } catch (e) {
      _log.captureOutput('[LocalSource] fetchWorks 失败: $e');
      DiagLog.add('[local] works 异常 serverPage=$serverPage: $e');
      return null;
    }
  }

  int? _readOptionalInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// 本地已入库作品 id 集合（一次性拉全量，离线歌单只展示这些作品）。
  /// 返回 null 表示本地服务不可用，调用方应保持原有数据而不是误删。
  Set<int>? _localWorkIdCache;
  DateTime? _localWorkIdCacheAt;

  Future<Set<int>?> localWorkIds({bool refresh = false}) async {
    if (!refresh &&
        _localWorkIdCache != null &&
        _localWorkIdCacheAt != null &&
        DateTime.now().difference(_localWorkIdCacheAt!) <
            const Duration(minutes: 10)) {
      return _localWorkIdCache;
    }
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/works/ids',
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) {
        DiagLog.add('[local] work-ids HTTP ${r.statusCode}');
        return null;
      }
      final data = jsonDecode(r.data ?? '{}');
      final raw = data is Map ? data['ids'] : null;
      if (raw is! List) return null;
      final ids = raw
          .whereType<num>()
          .map((value) => value.toInt())
          .toSet();
      _localWorkIdCache = ids;
      _localWorkIdCacheAt = DateTime.now();
      DiagLog.add('[local] work-ids -> ${ids.length} 条');
      return ids;
    } catch (e) {
      _log.captureOutput('[LocalSource] localWorkIds 失败: $e');
      return null;
    }
  }

  void invalidateLocalWorkIds() {
    _localWorkIdCache = null;
    _localWorkIdCacheAt = null;
  }

  /// 本地 Kikoeru 关键字搜索。仅本地模式/one 站不可达时使用。
  Future<Map<String, dynamic>?> searchWorks({
    required String keyword,
    int page = 1,
    String order = 'release',
    String sort = 'desc',
  }) async {
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/search',
        queryParameters: {
          'keyword': keyword,
          'page': page,
          'order': order,
          'sort': sort,
          'nsfw': 1,
        },
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
        ),
      );
      if (r.statusCode != 200) return null;
      final data = jsonDecode(r.data ?? '{}');
      return data is Map<String, dynamic> ? data : null;
    } catch (e) {
      DiagLog.add('[local] search 异常: $e');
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

  /// 单部作品刷新：先让服务端重新定位目录（原目录被移走时全库搜索），
  /// 再重扫该作品的文件清单；音频时长由服务端队列补扫，这里轮询进度。
  Future<LocalWorkRefreshResult> refreshWork(
    int workId, {
    void Function(LocalWorkRefreshProgress progress)? onProgress,
  }) async {
    final code = _workCode(workId);
    LocalWorkRefreshResult fail(String message) => LocalWorkRefreshResult(
          success: false,
          workId: workId,
          code: code,
          message: message,
          error: message,
        );

    onProgress?.call(LocalWorkRefreshProgress(
      phase: '定位文件夹',
      message: '正在查找 $code 的本地音声文件夹…',
    ));

    final base = await resolveHost();
    if (base == null) return fail('本地 Kikoeru 服务不可达');
    final token = await ensureToken();
    if (token == null) return fail('本地 Kikoeru 登录失败，请检查账号配置');

    final startedAt = DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic> data;
    try {
      final response = await _client.post<String>(
        '$base/api/work/scan/$workId',
        options: Options(
          headers: _authHeader(token),
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
      final body = jsonDecode(response.data ?? '{}');
      if (response.statusCode != 200) {
        final message = body is Map && body['error'] is String
            ? body['error'] as String
            : '刷新失败（HTTP ${response.statusCode}）';
        DiagLog.add('[refresh-work] $code HTTP ${response.statusCode}: $message');
        return fail(message);
      }
      if (body is! Map<String, dynamic>) {
        return fail('刷新失败：服务端返回格式异常');
      }
      data = body;
    } catch (e) {
      DiagLog.add('[refresh-work] $code 请求失败: $e');
      return fail('刷新失败：$e');
    }

    final moved = data['moved'] == true;
    final previousTrackCount = _readInt(data['previousTrackCount']);
    final trackCount = _readInt(data['trackCount']);
    final workScanQueued = data['workScanQueued'] == true;
    final duplicates = _readInt(data['duplicates']);
    final oldRootFolder = data['oldRootFolder'] as String? ?? '';
    final oldDir = data['oldDir'] as String? ?? '';
    final newRootFolder = data['newRootFolder'] as String? ?? '';
    final newDir = data['newDir'] as String? ?? '';

    onProgress?.call(LocalWorkRefreshProgress(
      phase: '更新入库记录',
      message: moved
          ? '已重新定位到 $newRootFolder/$newDir，正在同步文件清单…'
          : '目录仍存在，文件清单已同步，正在检查音频…',
      processed: 0,
      total: workScanQueued ? null : 1,
    ));

    var durationCompleted = !workScanQueued;
    if (workScanQueued) {
      durationCompleted = await _waitForWorkScanProgress(
        workId,
        code,
        startedAt,
        onProgress,
      );
    }

    final result = LocalWorkRefreshResult(
      success: true,
      workId: workId,
      code: code,
      moved: moved,
      duplicates: duplicates,
      oldRootFolder: oldRootFolder,
      oldDir: oldDir,
      newRootFolder: newRootFolder,
      newDir: newDir,
      previousTrackCount: previousTrackCount,
      trackCount: trackCount,
      workScanQueued: workScanQueued,
      durationCompleted: durationCompleted,
      message: '刷新完成',
    );
    onProgress?.call(LocalWorkRefreshProgress(
      phase: '完成',
      message: result.summary,
      processed: 1,
      total: 1,
    ));
    return result;
  }

  /// 轮询服务端 work-queue，跟踪当前这一部的音频时长补扫。
  Future<bool> _waitForWorkScanProgress(
    int workId,
    String code,
    int startedAt,
    void Function(LocalWorkRefreshProgress progress)? onProgress,
  ) async {
    final deadline = DateTime.now().add(const Duration(minutes: 3));
    while (DateTime.now().isBefore(deadline)) {
      final queue = await scanQueue();
      if (queue != null) {
        final current = queue['current'];
        if (current is Map && _readInt(current['id']) == workId) {
          final done = _readInt(current['filesDone']);
          final total = _readInt(current['filesTotal']);
          onProgress?.call(LocalWorkRefreshProgress(
            phase: '补扫音频',
            message: total > 0
                ? '正在读取音频时长 $done/$total…'
                : '正在扫描该作品的文件…',
            processed: done,
            total: total > 0 ? total : null,
          ));
        } else {
          final pending = queue['pending'];
          final isPending = pending is List &&
              pending.any((item) => item is Map && _readInt(item['id']) == workId);
          if (isPending) {
            onProgress?.call(const LocalWorkRefreshProgress(
              phase: '排队中',
              message: '已加入音频补扫队列，前面还有其他作品…',
            ));
          }
          final recent = queue['recent'];
          final isRecent = recent is List &&
              recent.any((item) =>
                  item is Map &&
                  _readInt(item['id']) == workId &&
                  _readInt(item['finishedAt']) >= startedAt);
          if (isRecent) {
            onProgress?.call(LocalWorkRefreshProgress(
              phase: '完成',
              message: '$code 的音频时长补扫完成',
              processed: 1,
              total: 1,
            ));
            return true;
          }
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    DiagLog.add('[refresh-work] $code 音频补扫等待超时');
    onProgress?.call(const LocalWorkRefreshProgress(
      phase: '文件清单已完成',
      message: '音频时长仍在后台补扫，可稍后播放时自动补齐。',
    ));
    return false;
  }

  int _readInt(dynamic value) => value is num ? value.toInt() : 0;

  String _workCode(int workId) {
    final digits = workId.toString();
    return 'RJ${digits.length < 6 ? digits.padLeft(6, '0') : digits}';
  }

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

      // HTTP 200 只代表 Engine.IO 的 POST 被接收，不代表命名空间连接成功、
      // 更不代表扫描子进程已经启动。必须等服务端 scanStatus 变成 running。
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final status = await scanStatus();
        if (status == null) continue;
        if (status['running'] == true) {
          _log.captureOutput('[LocalSource] 扫描已确认启动');
          return true;
        }
        final error = status['error'];
        if (error is String && error.trim().isNotEmpty) {
          _log.captureOutput('[LocalSource] 扫描启动失败: $error');
          return false;
        }
      }
      _log.captureOutput('[LocalSource] 扫描未确认启动（可能是管理后台鉴权失败）');
      return false;
    } catch (e) {
      _log.captureOutput('[LocalSource] 触发扫描失败: $e');
      return false;
    }
  }

  /// 读取服务端全库扫描状态；未启动/接口不可用时返回 null。
  Future<Map<String, dynamic>?> scanStatus() async {
    final base = await resolveHost();
    if (base == null) return null;
    final token = await ensureAdminToken();
    if (token == null) return null;
    try {
      final r = await _client.get<String>(
        '$base/api/scan/library-status',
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

  /// 启动一次全库扫描并轮询真实进度。
  ///
  /// 启动失败会返回 `started=false`；扫描过程中通过 [onProgress] 推送
  /// 服务端状态；完成/失败/超时都会返回结果，不会再用固定 60 秒盲等。
  Future<LibraryScanResult> scanLibrary({
    void Function(LibraryScanProgress progress)? onProgress,
    Duration timeout = const Duration(minutes: 10),
  }) async {
    // 扫描前把 FLU 当前的代理状态同步给 Kikoeru：
    // 有代理 → scanner 从 DLsite 抓完整元数据；无代理 → 只写本地基础信息。
    await syncProxyToServerConfig();
    final before = await worksTotalCount();
    final started = await triggerScan();
    if (!started) {
      return LibraryScanResult(
        started: false,
        finished: false,
        added: 0,
        totalBefore: before,
        totalAfter: before,
        message: '扫描未启动：管理后台鉴权失败或本地服务不可达',
        error: '扫描未启动',
      );
    }

    final startedAt = DateTime.now();
    var missingStatusTicks = 0;
    LibraryScanProgress? lastProgress;

    while (DateTime.now().difference(startedAt) < timeout) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final data = await scanStatus();
      if (data == null) {
        missingStatusTicks++;
        if (missingStatusTicks >= 6) {
          return LibraryScanResult(
            started: true,
            finished: false,
            added: 0,
            totalBefore: before,
            totalAfter: before,
            message: '扫描状态接口不可用，无法确认进度',
            error: '扫描状态接口不可用',
            progress: lastProgress,
          );
        }
        continue;
      }
      missingStatusTicks = 0;
      final progress = LibraryScanProgress.fromJson(data);
      lastProgress = progress;
      onProgress?.call(progress);

      final error = progress.error;
      if (error != null && error.trim().isNotEmpty) {
        final after = await worksTotalCount();
        return LibraryScanResult(
          started: true,
          finished: false,
          added: progress.added,
          totalBefore: before,
          totalAfter: after,
          message: error,
          error: error,
          progress: progress,
        );
      }

      if (!progress.running && progress.finishedAt != null) {
        invalidateLocalWorkIds();
        final after = await worksTotalCount();
        final added = progress.added > 0
            ? progress.added
            : (after > before ? after - before : 0);
        return LibraryScanResult(
          started: true,
          finished: true,
          added: added,
          totalBefore: before,
          totalAfter: after,
          message: progress.message ?? '扫描完成',
          progress: progress,
        );
      }
    }

    final after = await worksTotalCount();
    return LibraryScanResult(
      started: true,
      finished: false,
      added: lastProgress?.added ?? 0,
      totalBefore: before,
      totalAfter: after,
      message: '扫描超时，已停止等待；可稍后刷新查看',
      error: '扫描超时',
      progress: lastProgress,
    );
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

  /// 把 FLU 当前的代理状态写入 Kikoeru 的 config.json。
  /// 有代理时 scanner 才会走 DLsite 抓元数据；无代理时 scanner 只写本地基础信息。
  /// 配置变化且服务正在运行时重启服务使其生效。
  Future<bool> syncProxyToServerConfig({bool restartIfChanged = true}) async {
    await ProxyConfig.refreshSystemProxy();
    final file = serverConfigFile();
    if (file == null) {
      DiagLog.add('[config] 找不到 Kikoeru config.json，无法同步代理配置');
      return false;
    }
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map<String, dynamic>) return false;

      var host = '';
      var port = 0;
      final url = ProxyConfig.httpProxyUrl;
      if (url != null && url.isNotEmpty) {
        final uri = Uri.tryParse(url);
        if (uri != null && uri.host.isNotEmpty) {
          host = uri.host;
          port = uri.hasPort ? uri.port : 80;
        }
      }

      final oldHost = (raw['httpProxyHost'] as String? ?? '').trim();
      final oldPort = raw['httpProxyPort'] is num
          ? (raw['httpProxyPort'] as num).toInt()
          : 0;
      if (oldHost == host && oldPort == port) return true;

      raw['httpProxyHost'] = host;
      raw['httpProxyPort'] = port;
      const JsonEncoder encoder = JsonEncoder.withIndent('  ');
      file.writeAsStringSync(encoder.convert(raw));
      DiagLog.add('[config] 代理已同步: host=$host port=$port');

      if (restartIfChanged && await resolveHost() != null) {
        await restartServer();
      }
      return true;
    } catch (e) {
      DiagLog.add('[config] 同步代理配置失败: $e');
      return false;
    }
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
  /// 启动扫描并等待真实状态；不再用固定 60 秒盲等。
  /// 同一次进程内只跑一次，重进页面不会重复扫。
  static bool _startupScanStarted = false;

  /// 本次进程是否已经跑过启动扫描（页面重建时避免重复弹进度）。
  static bool get startupScanStarted => _startupScanStarted;

  Future<LibraryScanResult?> scanOnceForNewWorks({
    bool force = false,
    void Function(LibraryScanProgress progress)? onProgress,
  }) async {
    if (_startupScanStarted && !force) return null;
    _startupScanStarted = true;
    final before = await worksTotalCount();
    if (before <= 0) {
      DiagLog.add('[scan] 拿不到库总数，跳过启动扫描');
      return null;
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

    final result = await scanLibrary(onProgress: onProgress);
    if (!result.success) {
      DiagLog.add('[scan] 扫描失败: ${result.error ?? result.message}');
      return result;
    }

    final added = result.added;
    final after = result.totalAfter;
    DiagLog.add(
      '[scan] ${result.message}，新增 $added 部，总计 $after',
    );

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
    return result;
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

  /// 歌单作品快照的统一命名，离线详情和全量同步共用。
  static String playlistWorksSnapshotName(String id) => 'playlist_works_$id';

  Future<bool> writeSnapshot(String name, Object? data) async {
    try {
      final f = File(_snapshotPath(name));
      await f.writeAsString(jsonEncode({
        'savedAt': DateTime.now().toIso8601String(),
        'data': data,
      }));
      return true;
    } catch (e) {
      _log.captureOutput('[LocalSource] 写快照失败 $name: $e');
      return false;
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
