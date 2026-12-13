import "package:flutter_test/flutter_test.dart";
import "package:simple_live_app/modules/mine/account/douyu/qr_login_controller.dart";
import "package:simple_live_core/simple_live_core.dart";

class _FakeSession implements DouyuQrSessionContract {
  _FakeSession({
    required this.qrUrl,
    required this.polls,
    this.generateError,
  });

  final String qrUrl;
  final List<DouyuQrStatus> polls;
  final Object? generateError;

  int _pollIndex = 0;
  bool closed = false;

  @override
  String get did => "device-id";

  @override
  String get ltp0 => "ltp0-value";

  @override
  Future<String> generate() async {
    if (generateError != null) {
      throw generateError!;
    }
    return qrUrl;
  }

  @override
  Future<DouyuQrStatus> poll() async {
    if (_pollIndex >= polls.length) {
      return DouyuQrStatus.waiting;
    }
    return polls[_pollIndex++];
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  test("扫码状态从加载到未扫描、已扫码、授权并保存登录", () async {
    final session = _FakeSession(
      qrUrl: "https://m.douyu.com/qr",
      polls: [
        DouyuQrStatus.waiting,
        DouyuQrStatus.scanned,
        DouyuQrStatus.authorized,
      ],
    );
    String? savedCookie;
    String? savedDid;
    String? savedLtp0;
    var success = false;
    var toast = "";
    final controller = DouyuQRLoginController(
      sessionFactory: () => session,
      cookieExchanger: (did, ltp0) async {
        expect(did, "device-id");
        expect(ltp0, "ltp0-value");
        return "acf_auth=x; acf_jwt_token=y";
      },
      loginSaver: (cookie, did, ltp0) {
        savedCookie = cookie;
        savedDid = did;
        savedLtp0 = ltp0;
      },
      onLoginSuccess: () => success = true,
      toast: (message) => toast = message,
      pollInterval: const Duration(hours: 1),
    );

    await controller.loadQRCode();
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);
    expect(controller.qrcodeUrl.value, "https://m.douyu.com/qr");

    await controller.pollQRStatus(session);
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);

    await controller.pollQRStatus(session);
    expect(controller.qrStatus.value, DouyuQRStatus.scanned);
    expect(controller.message.value, contains("确认登录"));

    await controller.pollQRStatus(session);
    expect(savedCookie, "acf_auth=x; acf_jwt_token=y");
    expect(savedDid, "device-id");
    expect(savedLtp0, "ltp0-value");
    expect(success, isTrue);
    expect(toast, "斗鱼登录成功");
    controller.onClose();
  });

  test("二维码过期后刷新会关闭旧会话并重新生成", () async {
    final expiredSession = _FakeSession(
      qrUrl: "https://m.douyu.com/old",
      polls: [DouyuQrStatus.expired],
    );
    final refreshedSession = _FakeSession(
      qrUrl: "https://m.douyu.com/new",
      polls: [DouyuQrStatus.waiting],
    );
    var created = 0;
    final controller = DouyuQRLoginController(
      sessionFactory: () {
        created += 1;
        return created == 1 ? expiredSession : refreshedSession;
      },
      cookieExchanger: (_, __) async => "cookie",
      loginSaver: (_, __, ___) {},
      onLoginSuccess: () {},
      toast: (_) {},
      pollInterval: const Duration(hours: 1),
    );

    await controller.loadQRCode();
    await controller.pollQRStatus(expiredSession);
    expect(controller.qrStatus.value, DouyuQRStatus.expired);
    expect(expiredSession.closed, isFalse);

    await controller.loadQRCode();
    expect(expiredSession.closed, isTrue);
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);
    expect(controller.qrcodeUrl.value, "https://m.douyu.com/new");
    controller.onClose();
  });

  test("生成失败进入失败状态并可重试", () async {
    final failedSession = _FakeSession(
      qrUrl: "",
      polls: const [],
      generateError: const DouyuPassportException("斗鱼二维码生成失败，请刷新重试"),
    );
    final retrySession = _FakeSession(
      qrUrl: "https://m.douyu.com/retry",
      polls: [DouyuQrStatus.waiting],
    );
    var created = 0;
    final controller = DouyuQRLoginController(
      sessionFactory: () {
        created += 1;
        return created == 1 ? failedSession : retrySession;
      },
      cookieExchanger: (_, __) async => "cookie",
      loginSaver: (_, __, ___) {},
      onLoginSuccess: () {},
      toast: (_) {},
      pollInterval: const Duration(hours: 1),
    );

    await controller.loadQRCode();
    expect(controller.qrStatus.value, DouyuQRStatus.failed);
    expect(controller.message.value, "斗鱼二维码生成失败，请刷新重试");

    await controller.loadQRCode();
    expect(controller.qrStatus.value, DouyuQRStatus.unscanned);
    expect(controller.qrcodeUrl.value, "https://m.douyu.com/retry");
    controller.onClose();
  });
}
