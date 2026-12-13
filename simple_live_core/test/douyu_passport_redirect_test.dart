import "dart:async";
import "dart:convert";
import "dart:typed_data";

import "package:dio/dio.dart";
import "package:simple_live_core/simple_live_core.dart";
import "package:test/test.dart";

class _FakeTransport implements HttpClientAdapter {
  _FakeTransport(this.handler);

  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _response(
  String body, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    body,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ["text/plain"],
      ...?headers,
    },
  );
}

String _jwt() {
  String encode(Object value) {
    return base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll("=", "");
  }

  return "${encode({"alg": "none"})}."
      "${encode({"exp": DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}."
      "signature";
}

Dio _dio(_FakeTransport transport) {
  return Dio()..httpClientAdapter = transport;
}

void main() {
  test("safeAuth 跟随 302 到 www 域并在每一跳携带 LTP0", () async {
    var hop = 0;
    final jwt = _jwt();
    final dio = _dio(
      _FakeTransport((request) {
        hop += 1;
        expect(request.headers["Cookie"], contains("dy_did=device-id"));
        expect(request.headers["Cookie"], contains("LTP0=ltp0-secret"));
        if (hop == 1) {
          expect(request.uri.host, "passport.douyu.com");
          expect(request.uri.path, "/lapi/passport/iframe/safeAuth");
          return _response(
            "",
            statusCode: 302,
            headers: {
              "location": [
                "//www.douyu.com/api/passport/login?loginType=safeAuth",
              ],
            },
          );
        }
        expect(request.uri.host, "www.douyu.com");
        expect(request.uri.path, "/api/passport/login");
        return _response(
          "",
          headers: {
            "set-cookie": [
              "acf_auth=auth-value; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              "acf_uid=42; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              "acf_jwt_token=$jwt; Domain=.douyu.com; Path=/; Secure; HttpOnly",
            ],
          },
        );
      }),
    );
    final cookie = await DouyuPassportAuth.fetchPlaybackCookie(
      did: "device-id",
      ltp0: "ltp0-secret",
      dio: dio,
    );
    expect(hop, 2);
    expect(cookie, contains("acf_auth=auth-value"));
    expect(cookie, contains("acf_uid=42"));
    expect(cookie, contains("acf_jwt_token=$jwt"));
    expect(cookie.toLowerCase(), isNot(contains("ltp0")));
    expect(DouyuPassportAuth.isCookieExpired(cookie), isFalse);
  });

  test("safeAuth 兼容只有 acf_uid + acf_auth 的换票结果", () async {
    final dio = _dio(
      _FakeTransport((request) {
        return _response(
          "",
          headers: {
            "set-cookie": [
              "acf_auth=auth-only; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              "acf_uid=99; Domain=.douyu.com; Path=/; Secure; HttpOnly",
            ],
          },
        );
      }),
    );
    final cookie = await DouyuPassportAuth.fetchPlaybackCookie(
      did: "device-id",
      ltp0: "ltp0-secret",
      dio: dio,
    );
    expect(cookie, contains("acf_auth=auth-only"));
    expect(cookie, contains("acf_uid=99"));
    expect(cookie, isNot(contains("acf_jwt_token")));
  });
}
