import "package:flutter_test/flutter_test.dart";
import "package:get/get.dart";
import "package:qr_flutter/qr_flutter.dart";
import "package:simple_live_app/modules/mine/account/douyu/qr_login_controller.dart";
import "package:simple_live_app/modules/mine/account/douyu/qr_login_page.dart";
import "package:simple_live_core/simple_live_core.dart";

class _FakeSession implements DouyuQrSessionContract {
  @override
  String get did => "device-id";

  @override
  String get ltp0 => "ltp0-value";

  @override
  Future<String> generate() async => "https://m.douyu.com/qr";

  @override
  Future<DouyuQrStatus> poll() async => DouyuQrStatus.waiting;

  @override
  void close() {}
}

void main() {
  testWidgets("斗鱼扫码页显示二维码", (tester) async {
    Get.put(
      DouyuQRLoginController(
        sessionFactory: () => _FakeSession(),
        cookieExchanger: (_, __) async => "cookie",
        loginSaver: (_, __, ___) {},
        onLoginSuccess: () {},
        toast: (_) {},
        pollInterval: const Duration(hours: 1),
      ),
    );
    await tester.pumpWidget(
      const GetMaterialApp(home: DouyuQRLoginPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text("斗鱼扫码登录"), findsOneWidget);
    expect(find.text("请使用斗鱼手机 App 扫描二维码"), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);

    Get.delete<DouyuQRLoginController>(force: true);
  });
}
