import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Folo 官方 API 客户端。
///
/// 端点、请求体与鉴权方式取自官方 `@follow-app/client-sdk`（v0.3.98）与
/// `apps/cli/src/browser-login.ts`：所有请求同时带 Bearer 与 better-auth Cookie。
class FoloApi {
  static const String baseUrl = 'https://api.folo.is';
  static const String _tokenKey = 'folo_token';
  static const String _userKey = 'folo_user';
  static const String _emailKey = 'folo_email';
  static const String _passwordKey = 'folo_password';

  static final FoloApi instance = FoloApi._();

  FoloApi._();

  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'accept': 'application/json'},
    ),
  );

  String? _token;
  String? _email;
  String? _password;
  FoloUser? _user;

  String? get token => _token;

  String? get email => _email;

  FoloUser? get user => _user;

  /// 是否已保存可用于重新登录的账号密码
  bool get hasCredentials => _email != null && _password != null;

  Map<String, String> _authHeaders(String token) => {
    'Authorization': 'Bearer $token',
    'Cookie': '__Secure-better-auth.session_token=$token; better-auth.session_token=$token',
  };

  // ---------------------------------------------------------------- 登录

  /// 邮箱密码登录。服务端通过 `Set-Cookie` 下发 session token，落库的只有它。
  Future<FoloUser> signIn(String email, String password) async {
    try {
      final resp = await _dio.post(
        '/better-auth/sign-in/email',
        data: {'email': email, 'password': password},
        options: Options(headers: {'content-type': 'application/json'}),
      );

      final session = _readSessionCookie(resp) ?? _readTokenFromBody(resp.data);
      if (session == null) throw '服务端没有返回 session token';

      final user = _readUserFromBody(resp.data) ?? await _sessionUser(session);
      if (user == null) throw '服务端没有返回用户信息';

      _email = email;
      _password = password;
      await _persist(session, user);
      return user;
    } on DioException catch (e) {
      throw _errorText(e);
    }
  }

  /// 用已保存的账号密码重新登录，换一个新的 session token。
  Future<FoloUser> refreshSession() async {
    final email = _email;
    final password = _password;
    if (email == null || password == null) throw '未保存账号密码';
    return signIn(email, password);
  }

  /// 用凭据查会话；网络或服务端错误都转成服务端原文。
  Future<FoloUser?> _sessionUser(String token) async {
    try {
      return await _fetchSession(token);
    } on DioException catch (e) {
      throw _errorText(e);
    }
  }

  /// 把 DioException 还原成服务端原文（含 code），拿不到响应时退回 HTTP 状态。
  String _errorText(DioException e) {
    final body = e.response?.data;
    if (body is Map && body['message'] != null) {
      final code = body['code'];
      return code == null ? '${body['message']}' : '${body['message']} (code $code)';
    }
    final status = e.response?.statusCode;
    return status == null ? '${e.message}' : 'HTTP $status: ${e.message}';
  }

  /// 只从本地读取账号密码、session token 与账号信息，不发任何请求。
  Future<void> loadCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    _email = prefs.getString(_emailKey);
    _password = prefs.getString(_passwordKey);
    final saved = prefs.getString(_tokenKey);
    if (saved != null && saved.isNotEmpty) _token = saved;
    final cached = prefs.getString(_userKey);
    if (cached != null) _user = _decodeUser(cached);
  }

  Future<void> signOut() async {
    _token = null;
    _email = null;
    _password = null;
    _user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
    await prefs.remove(_emailKey);
    await prefs.remove(_passwordKey);
  }

  Future<void> _persist(String token, FoloUser user) async {
    _token = token;
    _user = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
    if (_email != null) await prefs.setString(_emailKey, _email!);
    if (_password != null) await prefs.setString(_passwordKey, _password!);
  }

  FoloUser? _decodeUser(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) return FoloUser.fromJson(data);
    } catch (_) {
      // 缓存损坏，忽略
    }
    return null;
  }

  FoloUser? _readUserFromBody(dynamic data) {
    if (data is Map && data['user'] is Map) {
      return FoloUser.fromJson(Map<String, dynamic>.from(data['user'] as Map));
    }
    return null;
  }

  String? _readSessionCookie(Response<dynamic> resp) {
    final cookies = resp.headers.map['set-cookie'];
    if (cookies == null) return null;
    for (final cookie in cookies) {
      final match = RegExp(r'(?:__Secure-)?better-auth\.session_token=([^;]+)').firstMatch(cookie);
      if (match != null) return Uri.decodeComponent(match.group(1)!);
    }
    return null;
  }

  /// 登录响应体里的 session token：`{token}` 或 `{session: {token}}`。
  String? _readTokenFromBody(dynamic data) {
    if (data is! Map) return null;
    final direct = data['token'];
    if (direct is String && direct.isNotEmpty) return direct;
    if (data['session'] is Map) {
      final value = (data['session'] as Map)['token'];
      if (value is String && value.isNotEmpty) return value;
    }
    return null;
  }

  /// 会话有效时返回用户，服务端返回 null 表示凭据无效；网络错误会抛出 DioException。
  Future<FoloUser?> _fetchSession(String token) async {
    final resp = await _dio.get('/better-auth/get-session', options: Options(headers: _authHeaders(token)));
    return _readUserFromBody(resp.data);
  }

  // ---------------------------------------------------------------- 通用请求

  Future<dynamic> _request(String method, String path, {Object? data, Map<String, dynamic>? query}) async {
    final current = _token;

    try {
      final resp = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(method: method, headers: current == null ? null : _authHeaders(current)),
      );

      final body = resp.data;
      if (body is Map) {
        final code = body['code'];
        if (code is int && code != 0) {
          throw '${body['message'] ?? '请求失败'} (code $code)';
        }
        return body.containsKey('data') ? body['data'] : body;
      }
      return body;
    } on DioException catch (e) {
      throw _errorText(e);
    }
  }

  // ---------------------------------------------------------------- 订阅

  Future<List<FoloSubscription>> subscriptions() async {
    final data = await _request('GET', '/subscriptions');
    if (data is! List) return [];
    return data
        .whereType<Map>()
        .map((item) => FoloSubscription.fromJson(Map<String, dynamic>.from(item)))
        .where((item) => item.feedId.isNotEmpty)
        .toList();
  }

  /// feedId -> 未读数
  Future<Map<String, int>> unreadCounts() async {
    final data = await _request('GET', '/reads');
    if (data is! Map) return {};
    return data.map((key, value) => MapEntry('$key', value is int ? value : 0));
  }

  Future<int> totalUnread() async {
    final data = await _request('GET', '/reads/total-count');
    if (data is Map && data['count'] is int) return data['count'] as int;
    return 0;
  }

  Future<void> subscribe(String url) async {
    await _request('POST', '/subscriptions', data: {'url': url, 'view': 0});
  }

  Future<void> unsubscribe(String feedId) async {
    await _request('DELETE', '/subscriptions', data: {'feedId': feedId});
  }

  // ---------------------------------------------------------------- 条目

  /// 拉取某个订阅最新的一页条目。
  ///
  /// 服务端单次最多返回 100 条（超过会被静默截断到 100），因此 [limit] 写死 100。
  /// 不做任何过滤：已读与星标状态都在响应里，由本地库按状态筛。
  Future<List<FoloEntry>> entries({required String feedId, int limit = 100, bool withContent = true}) async {
    final data = await _request(
      'POST',
      '/entries',
      data: {'feedId': feedId, 'limit': limit, 'withContent': withContent, 'sortOrder': 'desc'},
    );
    if (data is! List) return [];
    return data
        .whereType<Map>()
        .map((item) => FoloEntry.fromJson(Map<String, dynamic>.from(item)))
        .where((item) => item.id.isNotEmpty)
        .toList();
  }

  // ---------------------------------------------------------------- 已读 / 星标

  Future<void> markRead(List<String> entryIds) async {
    if (entryIds.isEmpty) return;
    await _request('POST', '/reads', data: {'entryIds': entryIds});
  }

  Future<void> markUnread(String entryId) async {
    await _request('DELETE', '/reads', data: {'entryId': entryId});
  }

  Future<void> star(String entryId, int view) async {
    await _request('POST', '/collections', data: {'entryId': entryId, 'view': view});
  }

  Future<void> unstar(String entryId) async {
    await _request('DELETE', '/collections', data: {'entryId': entryId});
  }
}
