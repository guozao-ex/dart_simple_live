import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:simple_live_core/simple_live_core.dart';
import 'package:test/test.dart';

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

ResponseBody _json(Object data, {Map<String, List<String>>? headers}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    200,
    headers: {
      Headers.contentTypeHeader: ["application/json"],
      ...?headers,
    },
  );
}

ResponseBody _text(
  String data, {
  Map<String, List<String>>? headers,
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    data,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ["text/plain"],
      ...?headers,
    },
  );
}

String _jwt({required int exp}) {
  String encode(Object value) {
    return base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll("=", "");
  }

  return "${encode({"alg": "none"})}.${encode({"exp": exp})}.signature";
}

Dio _dio(_FakeTransport transport) {
  return Dio()..httpClientAdapter = transport;
}

void main() {
  test("扫码会话覆盖未扫描、已扫描、已确认并取得 HttpOnly LTP0", () async {
    var polls = 0;
    final dio = _dio(
      _FakeTransport((request) {
        switch (request.uri.path) {
          case "/lapi/did/api/get":
            expect(request.uri.queryParameters["callback"], "slive_did");
            return _text('slive_did({"error":0,"data":{"did":"device-id"}});');
          case "/scan/generateCode":
            expect(request.method, "POST");
            expect(request.headers["Cookie"], contains("dy_did=device-id"));
            expect(request.data, contains("client_id=1"));
            expect(request.data, contains("isMultiAccount=0"));
            return _json({
              "error": 0,
              "data": {
                "code": "qr-session",
                "url": "https://m.douyu.com/test-qr",
              },
            });
          case "/japi/scan/auth":
            polls += 1;
            expect(request.uri.queryParameters["code"], "qr-session");
            expect(request.uri.queryParameters["time"], "1700000000000");
            if (polls == 1) {
              return _json({"error": -2});
            }
            if (polls == 2) {
              return _json({"error": 1});
            }
            return _json({
              "error": 0,
              "data": {"url": "https://passport.douyu.com/confirm"},
            });
          case "/confirm":
            expect(request.headers["Cookie"], contains("dy_did=device-id"));
            return _text(
              'appClient_json_callback({"error":0});',
              headers: {
                "set-cookie": [
                  "LTP0=ltp0-secret; Domain=.passport.douyu.com; Path=/; Secure; HttpOnly",
                ],
              },
            );
          default:
            throw StateError("Unexpected request: ${request.uri}");
        }
      }),
    );
    final session = DouyuQrSession(
      dio: dio,
      now: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    expect(await session.generate(), "https://m.douyu.com/test-qr");
    expect(await session.poll(), DouyuQrStatus.waiting);
    expect(await session.poll(), DouyuQrStatus.scanned);
    expect(await session.poll(), DouyuQrStatus.authorized);
    expect(session.did, "device-id");
    expect(session.ltp0, "ltp0-secret");
    session.close();
  });

  test("过期二维码返回 expired 且不产生续期凭据", () async {
    final dio = _dio(
      _FakeTransport((request) {
        if (request.uri.path == "/lapi/did/api/get") {
          return _text('cb({"error":0,"data":{"did":"device-id"}});');
        }
        if (request.uri.path == "/scan/generateCode") {
          return _json({
            "error": 0,
            "data": {"code": "expired", "url": "https://m.douyu.com/qr"},
          });
        }
        return _json({"error": -1});
      }),
    );
    final session = DouyuQrSession(dio: dio);
    await session.generate();
    expect(await session.poll(), DouyuQrStatus.expired);
    expect(session.ltp0, isEmpty);
    session.close();
  });

  test("确认后缺少 LTP0 时失败且错误信息不含敏感值", () async {
    final dio = _dio(
      _FakeTransport((request) {
        switch (request.uri.path) {
          case "/lapi/did/api/get":
            return _text('cb({"error":0,"data":{"did":"device-id"}});');
          case "/scan/generateCode":
            return _json({
              "error": 0,
              "data": {"code": "qr", "url": "https://m.douyu.com/qr"},
            });
          case "/japi/scan/auth":
            return _json({
              "error": 0,
              "data": {"url": "https://passport.douyu.com/confirm"},
            });
          default:
            return _text('cb({"error":0});');
        }
      }),
    );
    final session = DouyuQrSession(dio: dio);
    await session.generate();
    await expectLater(
      session.poll(),
      throwsA(
        isA<DouyuPassportException>().having(
          (e) => e.toString(),
          "message",
          isNot(contains("device-id")),
        ),
      ),
    );
    session.close();
  });

  test("safeAuth Cookie 包含登录字段且排除 LTP0", () async {
    final jwt = _jwt(exp: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600);
    final dio = _dio(
      _FakeTransport((request) {
        expect(request.uri.path, "/lapi/passport/iframe/safeAuth");
        expect(request.uri.queryParameters["client_id"], "1");
        expect(request.headers["Cookie"], contains("dy_did=device-id"));
        expect(request.headers["Cookie"], contains("LTP0=ltp0-secret"));
        return _text(
          'axiosJsonpCallback({"error":0});',
          headers: {
            "set-cookie": [
              "acf_auth=auth-secret; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              "acf_jwt_token=$jwt; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              "dy_did=device-id; Domain=.douyu.com; Path=/",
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
    expect(cookie, contains("acf_auth=auth-secret"));
    expect(cookie, contains("acf_jwt_token=$jwt"));
    expect(cookie, contains("dy_did=device-id"));
    expect(cookie.toLowerCase(), isNot(contains("ltp0")));
    expect(DouyuPassportAuth.isCookieExpired(cookie), isFalse);
  });

  test("JWT 过期判断与异常 Cookie", () {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final valid = "acf_jwt_token=${_jwt(exp: now + 3600)}";
    final expired = "acf_jwt_token=${_jwt(exp: now - 1)}";
    expect(DouyuPassportAuth.isCookieExpired(valid), isFalse);
    expect(DouyuPassportAuth.isCookieExpired(expired), isTrue);
    expect(DouyuPassportAuth.isCookieExpired("acf_auth=only"), isTrue);
  });

  test("完整日志模式下扫码会话不输出敏感值", () async {
    final messages = <String>[];
    final oldEnable = CoreLog.enableLog;
    final oldType = CoreLog.requestLogType;
    final oldPrint = CoreLog.onPrintLog;
    CoreLog.enableLog = true;
    CoreLog.requestLogType = RequestLogType.all;
    CoreLog.onPrintLog = (_, message) => messages.add(message);
    addTearDown(() {
      CoreLog.enableLog = oldEnable;
      CoreLog.requestLogType = oldType;
      CoreLog.onPrintLog = oldPrint;
    });
    final dio = _dio(
      _FakeTransport((request) {
        if (request.uri.path == "/lapi/did/api/get") {
          return _text('cb({"error":0,"data":{"did":"device-id"}});');
        }
        if (request.uri.path == "/scan/generateCode") {
          return _json({
            "error": 0,
            "data": {"code": "qr", "url": "https://m.douyu.com/qr"},
          });
        }
        if (request.uri.path == "/japi/scan/auth") {
          return _json({"error": -2});
        }
        return _text('cb({"error":0});');
      }),
    );
    final session = DouyuQrSession(dio: dio);
    await session.generate();
    await session.poll();
    expect(messages, isEmpty);
    session.close();
  });
}
