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

  String? get token => _token;

  bool get isSignedIn => _token != null && _token!.isNotEmpty;

  Map<String, String> _authHeaders(String token) => {
    'Authorization': 'Bearer $token',
    'Cookie': '__Secure-better-auth.session_token=$token; better-auth.session_token=$token',
  };

  // ---------------------------------------------------------------- 登录

  /// 接受三种输入：完整的 `folo://auth?token=xxx` 深链、一次性 token、已登录的会话 token。
  Future<FoloUser> signIn(String input) async {
    final raw = _normalizeToken(input);
    if (raw.isEmpty) throw '请输入 token';

    // 一次性 token 交换成功后响应体里已经带了用户信息，不必再校验一次会话
    try {
      final resp = await _dio.post(
        '/better-auth/one-time-token/apply',
        data: {'token': raw},
        options: Options(headers: {'content-type': 'application/json'}),
      );
      final session = _readSessionCookie(resp) ?? _readSessionFromBody(resp.data);
      if (session != null) {
        final user = _readUserFromBody(resp.data) ?? await _fetchSession(session);
        if (user != null) {
          await _persist(session, user);
          return user;
        }
      }
    } on DioException catch (e) {
      // 网络问题要如实报错，别误报成 token 无效
      final status = e.response?.statusCode;
      if (status == null || status >= 500) {
        throw '网络异常，请检查网络后重试';
      }
      // 其余情况说明不是一次性 token，下面按会话 token 再试一次
    }

    FoloUser? user;
    try {
      user = await _fetchSession(raw);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != 401 && status != 403) throw '网络异常，请检查网络后重试';
    }

    if (user != null) {
      await _persist(raw, user);
      return user;
    }

    throw 'token 无效或已过期';
  }

  /// 冷启动时用本地保存的 token 恢复会话。
  /// 网络异常时沿用上次缓存的账号，只有服务端明确否定凭据才清除本地 token。
  Future<FoloUser?> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_tokenKey);
    if (saved == null || saved.isEmpty) return null;

    final cached = prefs.getString(_userKey);

    try {
      final resp = await _dio.get('/better-auth/get-session', options: Options(headers: _authHeaders(saved)));
      final user = _readUserFromBody(resp.data);
      if (user != null) {
        await _persist(saved, user);
        return user;
      }
      // 服务端返回 null 表示会话已失效
      await prefs.remove(_tokenKey);
      await prefs.remove(_userKey);
      return null;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        await prefs.remove(_tokenKey);
        await prefs.remove(_userKey);
        return null;
      }
      if (cached != null) {
        final user = _decodeUser(cached);
        if (user != null) {
          _token = saved;
          return user;
        }
      }
      return null;
    }
  }

  Future<void> signOut() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userKey);
  }

  Future<void> _persist(String token, FoloUser user) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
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

  String _normalizeToken(String input) {
    var value = input.trim();
    if (value.contains('token=')) {
      value = value.split('token=').last.split('&').first;
    }
    if (value.contains('%')) {
      try {
        value = Uri.decodeComponent(value);
      } catch (_) {
        // 保持原样，交给服务端判断
      }
    }
    return value;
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

  String? _readSessionFromBody(dynamic data) {
    if (data is Map && data['session'] is Map) {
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
    if (current == null) throw '尚未登录';

    try {
      final resp = await _dio.request<dynamic>(
        path,
        data: data,
        queryParameters: query,
        options: Options(method: method, headers: _authHeaders(current)),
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
      final body = e.response?.data;
      if (body is Map && body['message'] != null) throw '${body['message']}';
      throw '网络请求失败: ${e.message}';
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

  /// [olderThan] 用于向下翻页，取比该时间更早的条目。
  ///
  /// 注意：服务端把 `publishedAfter` / `publishedBefore` 的语义写反了（实测
  /// `publishedAfter` 返回的是更早的条目，`publishedBefore` 返回更晚的），
  /// 因此这里按实测行为发送 `publishedAfter`。
  Future<List<FoloEntry>> entries({
    String? feedId,
    bool? read,
    bool? isCollection,
    int limit = 50,
    bool withContent = true,
    DateTime? olderThan,
  }) async {
    final data = await _request(
      'POST',
      '/entries',
      data: {
        'feedId': ?feedId,
        'read': ?read,
        'isCollection': ?isCollection,
        'publishedAfter': ?olderThan?.toUtc().toIso8601String(),
        'limit': limit,
        'withContent': withContent,
        'sortOrder': 'desc',
      },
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
