import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

enum DouyuQrStatus { waiting, scanned, expired, authorized }

/// 扫码会话契约，便于页面控制器在不发网络请求的情况下测试状态机。
abstract interface class DouyuQrSessionContract {
  String get did;
  String get ltp0;

  Future<String> generate();
  Future<DouyuQrStatus> poll();
  void close();
}

/// 斗鱼 Passport 登录失败。消息固定且不包含 Cookie、LTP0、JWT 或授权 URL。
class DouyuPassportException implements Exception {
  final String message;

  const DouyuPassportException(this.message);

  @override
  String toString() => message;
}

/// 斗鱼 Passport 扫码会话。
///
/// 使用独立的 Dio 实例，不接入应用或 core 的 HTTP 日志拦截器。会话内维护
/// 自己的 Cookie jar，只允许访问 HTTPS 的 douyu.com 域。
class DouyuQrSession implements DouyuQrSessionContract {
  DouyuQrSession({Dio? dio, DateTime Function()? now})
    : _dio = dio ?? _createDio(),
      _ownsDio = dio == null,
      _now = now ?? DateTime.now;

  static const String defaultDid = "10000000000000000000000000001501";
  static final Uri _passport = Uri.parse("https://passport.douyu.com/");
  static const String _userAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

  final Dio _dio;
  final bool _ownsDio;
  final DateTime Function() _now;
  final _DouyuCookieJar _cookies = _DouyuCookieJar();
  final CancelToken _cancel = CancelToken();

  String _code = "";
  String _did = "";
  String _latestLtp0 = "";

  @override
  String get did => _did;

  @override
  String get ltp0 => _latestLtp0;

  @override
  Future<String> generate() async {
    _cookies.clear();
    _code = "";
    _did = "";
    _latestLtp0 = "";

    final device = await _requestJson(
      _passport.resolve("/lapi/did/api/get"),
      query: {"client_id": "1", "callback": "slive_did"},
    );
    final data = device["data"];
    final deviceId = data is Map ? data["did"]?.toString() ?? "" : "";
    _did = deviceId.isEmpty ? defaultDid : deviceId;
    _cookies.set("dy_did", _did, domain: "douyu.com");

    final result = await _requestJson(
      _passport.resolve("/scan/generateCode"),
      data: {"client_id": "1", "isMultiAccount": "0"},
    );
    if (result["error"] != 0) {
      throw const DouyuPassportException("斗鱼二维码生成失败，请刷新重试");
    }
    final codeData = result["data"];
    final code = codeData is Map ? codeData["code"]?.toString() ?? "" : "";
    final url = codeData is Map ? codeData["url"]?.toString() ?? "" : "";
    if (code.isEmpty || url.isEmpty) {
      throw const DouyuPassportException("斗鱼二维码生成失败，请刷新重试");
    }
    _code = code;
    return url;
  }

  @override
  Future<DouyuQrStatus> poll() async {
    if (_code.isEmpty) {
      return DouyuQrStatus.expired;
    }
    final result = await _requestJson(
      _passport.resolve("/japi/scan/auth"),
      query: {"code": _code, "time": _now().millisecondsSinceEpoch.toString()},
    );
    switch (result["error"]) {
      case -2:
        return DouyuQrStatus.waiting;
      case 1:
        return DouyuQrStatus.scanned;
      case -1:
        _code = "";
        return DouyuQrStatus.expired;
      case 0:
        final data = result["data"];
        final url = data is Map ? data["url"]?.toString() ?? "" : "";
        if (url.isEmpty) {
          throw const DouyuPassportException("斗鱼登录确认失败，请刷新二维码重试");
        }
        await _requestJson(
          _passport.resolve(url),
          query: {"callback": "appClient_json_callback"},
        );
        if (_did.isEmpty || _latestLtp0.isEmpty) {
          throw const DouyuPassportException("斗鱼登录凭据未生效，请刷新二维码重试");
        }
        _code = "";
        return DouyuQrStatus.authorized;
      default:
        throw const DouyuPassportException("斗鱼暂时无法确认登录，请刷新重试");
    }
  }

  Future<Map<String, dynamic>> _requestJson(
    Uri uri, {
    Map<String, String>? query,
    Map<String, String>? data,
  }) async {
    if (query != null) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...query});
    }
    for (var redirects = 0; redirects < 5; redirects++) {
      _validateUri(uri);
      final response = await _dio.requestUri<String>(
        uri,
        data: data == null ? null : Uri(queryParameters: data).query,
        cancelToken: _cancel,
        options: Options(
          method: data == null ? "GET" : "POST",
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          headers: {
            "Referer": _passport.toString(),
            "Origin": "https://passport.douyu.com",
            "User-Agent": _userAgent,
            "Cookie": _cookies.headerFor(uri),
          },
        ),
      );
      _cookies.capture(response.headers["set-cookie"], uri);
      _recordLatestLtp0(response.headers["set-cookie"]);
      if ((response.statusCode ?? 200) >= 300) {
        final location = response.headers.value("location");
        if (location == null || location.isEmpty) {
          throw const DouyuPassportException("斗鱼登录跳转失败");
        }
        uri = uri.resolve(location);
        data = null;
        continue;
      }
      return _decodeJson(response.data ?? "");
    }
    throw const DouyuPassportException("斗鱼登录跳转次数过多");
  }

  static Map<String, dynamic> _decodeJson(String raw) {
    var text = raw.trim();
    if (text.isEmpty) {
      throw const DouyuPassportException("斗鱼登录响应为空");
    }
    if (!text.startsWith("{")) {
      final callback = RegExp(
        r"^[\w.$]+\s*\(([\s\S]*)\)\s*;?$",
      ).firstMatch(text);
      if (callback == null) {
        throw const DouyuPassportException("斗鱼登录响应无效");
      }
      text = callback.group(1)!;
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        throw const DouyuPassportException("斗鱼登录响应无效");
      }
      return Map<String, dynamic>.from(decoded);
    } on DouyuPassportException {
      rethrow;
    } catch (_) {
      throw const DouyuPassportException("斗鱼登录响应无效");
    }
  }

  static void _validateUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (uri.scheme != "https" ||
        !(host == "douyu.com" || host.endsWith(".douyu.com"))) {
      throw const DouyuPassportException("斗鱼登录地址无效");
    }
  }

  void _recordLatestLtp0(List<String>? setCookies) {
    for (final raw in setCookies ?? const <String>[]) {
      Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(raw);
      } catch (_) {
        continue;
      }
      if (cookie.name.toLowerCase() != "ltp0" || cookie.value.isEmpty) {
        continue;
      }
      final expired =
          cookie.maxAge == 0 ||
          (cookie.expires != null && !cookie.expires!.isAfter(DateTime.now()));
      if (!expired) {
        _latestLtp0 = cookie.value;
      }
    }
  }

  @override
  void close() {
    if (!_cancel.isCancelled) {
      _cancel.cancel();
    }
    _cookies.clear();
    if (_ownsDio) {
      _dio.close(force: true);
    }
  }
}

/// 使用 Passport 的 safeAuth 换取完整播放 Cookie。
class DouyuPassportAuth {
  static const String defaultDid = "10000000000000000000000000001501";
  static final Uri _passport = Uri.parse("https://passport.douyu.com/");
  static const String _userAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

  static const int _maxRedirects = 6;

  /// safeAuth 不是一次请求就下发 Cookie：第一跳通常 302 到 www 域，
  /// 真正的 acf_* 登录 Cookie 在后续跳下发。这里逐跳跟随并累积 Set-Cookie。
  static Future<String> fetchPlaybackCookie({
    required String did,
    required String ltp0,
    Dio? dio,
  }) async {
    if (did.isEmpty || ltp0.isEmpty) {
      throw const DouyuPassportException("斗鱼登录凭据缺失，请重新扫码");
    }
    final client = dio ?? _createDio();
    final ownsClient = dio == null;
    try {
      final now = DateTime.now().millisecondsSinceEpoch.toString();
      var uri = _passport
          .resolve("/lapi/passport/iframe/safeAuth")
          .replace(
            queryParameters: {
              "client_id": "1",
              "t": now,
              "_": now,
              "callback": "axiosJsonpCallback",
            },
          );
      final fields = <String, String>{};
      var hops = 0;
      while (hops < _maxRedirects) {
        hops += 1;
        final response = await client.get<String>(
          uri.toString(),
          options: Options(
            responseType: ResponseType.plain,
            followRedirects: false,
            validateStatus: (status) =>
                status != null && status >= 200 && status < 400,
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 15),
            headers: {
              "Referer": "https://www.douyu.com/",
              "Origin": "https://www.douyu.com",
              "Accept": "*/*",
              "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
              "User-Agent": _userAgent,
              // 每一跳都带原始续期凭据，换票链后段靠 LTP0 认人。
              "Cookie": "dy_did=$did; LTP0=$ltp0",
            },
          ),
        );
        final setCookies = response.headers["set-cookie"] ?? const <String>[];
        _collectSetCookieFields(setCookies, fields);
        final status = response.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          final location = response.headers.value("location");
          if (location == null || location.isEmpty) {
            break;
          }
          uri = _resolveRedirect(uri, location);
          continue;
        }
        break;
      }
      final cookie = fields.entries
          .map((entry) => "${entry.key}=${entry.value}")
          .join("; ");
      if (!_isUsableCookie(cookie)) {
        throw const DouyuPassportException("斗鱼登录凭据未生效，请重新扫码");
      }
      return cookie;
    } on DouyuPassportException {
      rethrow;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        rethrow;
      }
      throw const DouyuPassportException("斗鱼登录凭据获取失败，请稍后重试");
    } catch (_) {
      throw const DouyuPassportException("斗鱼登录凭据获取失败，请稍后重试");
    } finally {
      if (ownsClient) {
        client.close(force: true);
      }
    }
  }

  static void _collectSetCookieFields(
    List<String>? rawList,
    Map<String, String> fields,
  ) {
    for (final raw in rawList ?? const <String>[]) {
      Cookie cookie;
      try {
        cookie = Cookie.fromSetCookieValue(raw);
      } catch (_) {
        continue;
      }
      final lowerName = cookie.name.toLowerCase();
      fields.removeWhere((key, _) => key.toLowerCase() == lowerName);
      final cleared =
          cookie.maxAge == 0 ||
          (cookie.expires != null && !cookie.expires!.isAfter(DateTime.now()));
      if (cleared || cookie.value.isEmpty) {
        continue;
      }
      fields[cookie.name] = cookie.value;
    }
  }

  static bool _isUsableCookie(String cookie) {
    if (cookie.isEmpty) {
      return false;
    }
    if (cookieValue(cookie, "acf_jwt_token").isNotEmpty) {
      return !isCookieExpired(cookie);
    }
    return cookieValue(cookie, "acf_uid").isNotEmpty &&
        cookieValue(cookie, "acf_auth").isNotEmpty;
  }

  static Uri _resolveRedirect(Uri base, String location) {
    var raw = location.trim();
    if (raw.startsWith("//")) {
      raw = "${base.scheme}:$raw";
    }
    final next = base.resolve(raw);
    final host = next.host.toLowerCase();
    if (next.scheme != "https" ||
        !(host == "douyu.com" || host.endsWith(".douyu.com"))) {
      throw const DouyuPassportException("斗鱼登录地址无效");
    }
    return next;
  }

  static String cookieValue(String cookie, String name) {
    for (final part in cookie.split(";")) {
      final item = part.trim();
      final index = item.indexOf("=");
      if (index <= 0) {
        continue;
      }
      if (item.substring(0, index).trim().toLowerCase() == name.toLowerCase()) {
        return item.substring(index + 1).trim();
      }
    }
    return "";
  }

  /// 播放 Cookie 的 JWT 是否已过期；缺失或无法解析时按已过期处理。
  static bool isCookieExpired(String cookie) {
    final jwt = cookieValue(cookie, "acf_jwt_token");
    if (jwt.isEmpty) {
      return true;
    }
    try {
      final parts = jwt.split(".");
      if (parts.length < 2) {
        return true;
      }
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map) {
        return true;
      }
      final exp = payload["exp"];
      if (exp is! num) {
        return true;
      }
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return now >= exp.toInt();
    } catch (_) {
      return true;
    }
  }
}

Dio _createDio() {
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
}

class _DouyuCookieJar {
  final Map<String, Cookie> _cookies = {};

  void clear() => _cookies.clear();

  void set(
    String name,
    String value, {
    required String domain,
    String path = "/",
  }) {
    final normalizedDomain = domain.toLowerCase().replaceFirst(
      RegExp(r"^\."),
      "",
    );
    _cookies[_key(normalizedDomain, path, name)] = Cookie(name, value)
      ..domain = normalizedDomain
      ..path = path
      ..secure = true;
  }

  String value(String name) {
    for (final cookie in _cookies.values) {
      if (!_isExpired(cookie) &&
          cookie.name.toLowerCase() == name.toLowerCase()) {
        return cookie.value;
      }
    }
    return "";
  }

  void capture(List<String>? setCookies, Uri uri) {
    for (final raw in setCookies ?? const <String>[]) {
      if (raw.trim().isEmpty) {
        continue;
      }
      final cookie = Cookie.fromSetCookieValue(raw);
      final host = uri.host.toLowerCase();
      final domain = (cookie.domain ?? host).toLowerCase().replaceFirst(
        RegExp(r"^\."),
        "",
      );
      if (host != domain && !host.endsWith(".$domain")) {
        continue;
      }
      final path = cookie.path ?? "/";
      final key = _key(domain, path, cookie.name);
      if (cookie.maxAge == 0 ||
          (cookie.expires != null &&
              !cookie.expires!.isAfter(DateTime.now()))) {
        _cookies.remove(key);
        continue;
      }
      cookie.domain = domain;
      cookie.path = path;
      _cookies[key] = cookie;
    }
  }

  String headerFor(Uri uri) {
    final host = uri.host.toLowerCase();
    final path = uri.path.isEmpty ? "/" : uri.path;
    final values = <String>[];
    for (final cookie in _cookies.values) {
      if (_isExpired(cookie)) {
        continue;
      }
      final domain = (cookie.domain ?? "").toLowerCase();
      if (domain.isEmpty) {
        continue;
      }
      if (host != domain && !host.endsWith(".$domain")) {
        continue;
      }
      final cookiePath = cookie.path ?? "/";
      if (!path.startsWith(cookiePath)) {
        continue;
      }
      values.add("${cookie.name}=${cookie.value}");
    }
    return values.join("; ");
  }

  String playbackCookie() {
    final values = <String>[];
    for (final cookie in _cookies.values) {
      if (_isExpired(cookie) ||
          cookie.name.toLowerCase() == "ltp0" ||
          cookie.value.isEmpty) {
        continue;
      }
      values.add("${cookie.name}=${cookie.value}");
    }
    return values.join("; ");
  }

  static bool _isExpired(Cookie cookie) {
    return cookie.maxAge == 0 ||
        (cookie.expires != null && !cookie.expires!.isAfter(DateTime.now()));
  }

  static String _key(String domain, String path, String name) {
    return "${domain.toLowerCase()}${path.toLowerCase()}|${name.toLowerCase()}";
  }
}
