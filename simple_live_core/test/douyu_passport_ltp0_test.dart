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

ResponseBody _text(String data, {Map<String, List<String>>? headers}) {
  return ResponseBody.fromString(
    data,
    200,
    headers: {
      Headers.contentTypeHeader: ["text/plain"],
      ...?headers,
    },
  );
}

void main() {
  test("轮询成功响应中的 LTP0 覆盖更早的游客 LTP0", () async {
    final transport = _FakeTransport((request) {
      switch (request.uri.path) {
        case "/lapi/did/api/get":
          return _text(
            'cb({"error":0,"data":{"did":"device-id"}});',
            headers: {
              "set-cookie": [
                "LTP0=guest-token; Domain=.douyu.com; Path=/; Secure; HttpOnly",
              ],
            },
          );
        case "/scan/generateCode":
          return _json({
            "error": 0,
            "data": {"code": "qr", "url": "https://m.douyu.com/qr"},
          });
        case "/japi/scan/auth":
          return _json(
            {
              "error": 0,
              "data": {"url": "https://passport.douyu.com/confirm"},
            },
            headers: {
              "set-cookie": [
                "LTP0=login-token; Domain=.passport.douyu.com; Path=/; Secure; HttpOnly",
              ],
            },
          );
        default:
          return _text('appClient_json_callback({"error":0});');
      }
    });
    final session = DouyuQrSession(dio: Dio()..httpClientAdapter = transport);
    await session.generate();
    expect(await session.poll(), DouyuQrStatus.authorized);
    expect(session.ltp0, "login-token");
    session.close();
  });
}
