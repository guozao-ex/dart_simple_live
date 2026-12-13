import "dart:async";

import "package:flutter_smart_dialog/flutter_smart_dialog.dart";
import "package:get/get.dart";
import "package:simple_live_app/services/douyu_account_service.dart";
import "package:simple_live_core/simple_live_core.dart";

enum DouyuQRStatus { loading, unscanned, scanned, expired, failed }

typedef DouyuQrSessionFactory = DouyuQrSessionContract Function();
typedef DouyuCookieExchanger = Future<String> Function(String did, String ltp0);
typedef DouyuLoginSaver = void Function(String cookie, String did, String ltp0);

class DouyuQRLoginController extends GetxController {
  DouyuQRLoginController({
    DouyuQrSessionFactory? sessionFactory,
    DouyuCookieExchanger? cookieExchanger,
    DouyuLoginSaver? loginSaver,
    void Function()? onLoginSuccess,
    void Function(String message)? toast,
    this.pollInterval = const Duration(seconds: 2),
  }) : _sessionFactory = sessionFactory ?? DouyuQrSession.new,
       _cookieExchanger =
           cookieExchanger ??
           ((did, ltp0) =>
               DouyuPassportAuth.fetchPlaybackCookie(did: did, ltp0: ltp0)),
       _loginSaver =
           loginSaver ??
           ((cookie, did, ltp0) => DouyuAccountService.instance
               .savePassportLogin(cookie: cookie, did: did, ltp0: ltp0)),
       _onLoginSuccess = onLoginSuccess ?? Get.back,
       _toast = toast ?? SmartDialog.showToast;

  final DouyuQrSessionFactory _sessionFactory;
  final DouyuCookieExchanger _cookieExchanger;
  final DouyuLoginSaver _loginSaver;
  final void Function() _onLoginSuccess;
  final void Function(String message) _toast;
  final Duration pollInterval;

  final qrcodeUrl = "".obs;
  final qrStatus = DouyuQRStatus.loading.obs;
  final message = "正在获取斗鱼二维码…".obs;

  DouyuQrSessionContract? _session;
  Timer? _timer;
  bool _polling = false;
  bool _closed = false;
  int _epoch = 0;

  @override
  void onInit() {
    super.onInit();
    loadQRCode();
  }

  Future<void> loadQRCode() async {
    _timer?.cancel();
    _session?.close();

    final epoch = ++_epoch;
    final session = _sessionFactory();
    _session = session;
    qrcodeUrl.value = "";
    qrStatus.value = DouyuQRStatus.loading;
    message.value = "正在获取斗鱼二维码…";

    try {
      final url = await session.generate();
      if (_closed || epoch != _epoch) {
        return;
      }
      qrcodeUrl.value = url;
      qrStatus.value = DouyuQRStatus.unscanned;
      message.value = "请使用斗鱼手机 App 扫描二维码";
      _timer = Timer.periodic(pollInterval, (_) => pollQRStatus(session));
    } on DouyuPassportException catch (e) {
      if (_closed || epoch != _epoch) {
        return;
      }
      _fail(e.message);
    } catch (_) {
      if (_closed || epoch != _epoch) {
        return;
      }
      _fail("二维码加载失败，请刷新重试");
    }
  }

  Future<void> pollQRStatus(DouyuQrSessionContract session) async {
    if (_polling || _closed || session != _session) {
      return;
    }
    _polling = true;
    try {
      final status = await session.poll();
      if (_closed || session != _session) {
        return;
      }
      switch (status) {
        case DouyuQrStatus.waiting:
          qrStatus.value = DouyuQRStatus.unscanned;
          break;
        case DouyuQrStatus.scanned:
          qrStatus.value = DouyuQRStatus.scanned;
          message.value = "已扫描，请在手机上确认登录";
          break;
        case DouyuQrStatus.expired:
          _timer?.cancel();
          qrStatus.value = DouyuQRStatus.expired;
          message.value = "二维码已过期，请刷新";
          break;
        case DouyuQrStatus.authorized:
          _timer?.cancel();
          message.value = "正在保存登录信息…";
          final cookie = await _cookieExchanger(session.did, session.ltp0);
          if (_closed || session != _session) {
            return;
          }
          _loginSaver(cookie, session.did, session.ltp0);
          _toast("斗鱼登录成功");
          _onLoginSuccess();
          return;
      }
    } on DouyuPassportException catch (e) {
      if (_closed || session != _session) {
        return;
      }
      _fail(e.message);
    } catch (_) {
      if (_closed || session != _session) {
        return;
      }
      _fail("登录确认失败，请刷新二维码重试");
    } finally {
      _polling = false;
    }
  }

  void _fail(String text) {
    _timer?.cancel();
    qrStatus.value = DouyuQRStatus.failed;
    message.value = text;
  }

  @override
  void onClose() {
    _closed = true;
    _timer?.cancel();
    _session?.close();
    super.onClose();
  }
}
