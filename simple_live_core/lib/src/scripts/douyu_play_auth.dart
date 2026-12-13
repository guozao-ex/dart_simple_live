import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:simple_live_core/src/common/core_error.dart';
import 'package:simple_live_core/src/common/http_client.dart';

class DouyuEncryption {
  final String key;
  final String randStr;
  final String encData;
  final int encTime;
  final int isSpecial;

  DouyuEncryption({
    required this.key,
    required this.randStr,
    required this.encData,
    required this.encTime,
    required this.isSpecial,
  });

  factory DouyuEncryption.fromJson(Map data) {
    return DouyuEncryption(
      key: data["key"]?.toString() ?? "",
      randStr: data["rand_str"]?.toString() ?? "",
      encData: data["enc_data"]?.toString() ?? "",
      encTime: data["enc_time"] is num ? (data["enc_time"] as num).toInt() : 0,
      isSpecial: data["is_special"] is num
          ? (data["is_special"] as num).toInt()
          : 0,
    );
  }

  bool get isValid => key.isNotEmpty && encData.isNotEmpty;
}

class DouyuPlayAuth {
  static const String defaultDid = "10000000000000000000000000001501";
  static const String origin = "https://www.douyu.com";
  static const String defaultUserAgent =
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36";
  static const Duration cacheTtl = Duration(minutes: 5);

  static final Map<String, _CachedEncryption> _encryptionCache = {};

  /// 去掉浏览器复制请求头时可能带上的 `Cookie:` 前缀与换行。
  static String normalizeCookie(String raw) {
    var value = raw.trim();
    if (value.toLowerCase().startsWith("cookie:")) {
      value = value.substring("cookie:".length).trim();
    }
    return value.replaceAll(RegExp(r"[\r\n]+"), " ").trim();
  }

  /// 从完整 Cookie 中读取指定字段。
  static String cookieValue(String cookie, String name) {
    final value = normalizeCookie(cookie);
    for (final part in value.split(";")) {
      final item = part.trim();
      final index = item.indexOf("=");
      if (index <= 0) {
        continue;
      }
      if (item.substring(0, index).trim() == name) {
        return item.substring(index + 1).trim();
      }
    }
    return "";
  }

  /// 参与签名的设备号：优先登录 Cookie 的 acf_did，其次 dy_did。
  static String didFromCookie(String cookie) {
    final acfDid = cookieValue(cookie, "acf_did");
    if (acfDid.isNotEmpty) {
      return acfDid;
    }
    final dyDid = cookieValue(cookie, "dy_did");
    if (dyDid.isNotEmpty) {
      return dyDid;
    }
    return defaultDid;
  }

  static Map<String, dynamic> requestHeaders({
    required String roomId,
    String cookie = "",
  }) {
    final headers = <String, dynamic>{
      "referer": "$origin/$roomId",
      "origin": origin,
      "user-agent": defaultUserAgent,
    };
    final cookieHeader = normalizeCookie(cookie);
    if (cookieHeader.isNotEmpty) {
      headers["cookie"] = cookieHeader;
    }
    return headers;
  }

  static Future<DouyuEncryption> getEncryption({
    required String roomId,
    String cookie = "",
    String? did,
  }) async {
    final resolvedDid = (did == null || did.isEmpty)
        ? didFromCookie(cookie)
        : did;
    final cacheKey = _encryptionCacheKey(resolvedDid, cookie);
    final cached = _encryptionCache[cacheKey];
    if (cached != null && cached.expireAt.isAfter(DateTime.now())) {
      return cached.value;
    }

    final result = await HttpClient.instance.getJson(
      "$origin/wgapi/livenc/liveweb/websec/getEncryption",
      queryParameters: {"did": resolvedDid},
      header: requestHeaders(roomId: roomId, cookie: cookie),
    );
    if (result is! Map) {
      throw CoreError("斗鱼加密参数返回了无效数据");
    }
    final error = result["error"];
    final data = result["data"];
    if (error != 0 || data is! Map) {
      throw CoreError("斗鱼加密参数获取失败：${result["msg"] ?? error}");
    }
    final value = DouyuEncryption.fromJson(data);
    if (!value.isValid) {
      throw CoreError("斗鱼加密参数缺少关键字段");
    }
    _encryptionCache[cacheKey] = _CachedEncryption(
      value,
      DateTime.now().add(cacheTtl),
    );
    return value;
  }

  static String _encryptionCacheKey(String did, String cookie) {
    final uid = cookieValue(cookie, "acf_uid");
    final auth = cookieValue(cookie, "acf_auth");
    return "$did|$uid|$auth";
  }

  static Future<String> sign({
    required String roomId,
    required int rate,
    String cdn = "",
    String cookie = "",
  }) async {
    final did = didFromCookie(cookie);
    final encryption = await getEncryption(
      roomId: roomId,
      cookie: cookie,
      did: did,
    );
    return buildQuery(
      encData: encryption.encData,
      key: encryption.key,
      randStr: encryption.randStr,
      encTime: encryption.encTime,
      isSpecial: encryption.isSpecial,
      roomId: roomId,
      timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      rate: rate,
      cdn: cdn,
      did: did,
    );
  }

  static String buildAuth({
    required String key,
    required String randStr,
    required int encTime,
    required int isSpecial,
    required String roomId,
    required int timestamp,
  }) {
    var secret = randStr;
    for (var i = 0; i < encTime; i++) {
      secret = md5.convert(utf8.encode("$secret$key")).toString();
    }
    final salt = isSpecial == 1 ? "" : "$roomId$timestamp";
    return md5.convert(utf8.encode("$secret$key$salt")).toString();
  }

  static String buildQuery({
    required String encData,
    required String key,
    required String randStr,
    required int encTime,
    required int isSpecial,
    required String roomId,
    required int timestamp,
    required int rate,
    String cdn = "",
    required String did,
  }) {
    final auth = buildAuth(
      key: key,
      randStr: randStr,
      encTime: encTime,
      isSpecial: isSpecial,
      roomId: roomId,
      timestamp: timestamp,
    );
    return Uri(
      queryParameters: {
        "enc_data": encData,
        "tt": "$timestamp",
        "did": did,
        "auth": auth,
        "cdn": cdn,
        "ver": "Douyu_new",
        "rate": "$rate",
        "hevc": "0",
        "fa": "0",
        "ive": "0",
      },
    ).query;
  }

  /// 仅供测试清理进程内缓存。
  static void clearEncryptionCache() {
    _encryptionCache.clear();
  }
}

class _CachedEncryption {
  final DouyuEncryption value;
  final DateTime expireAt;

  _CachedEncryption(this.value, this.expireAt);
}
