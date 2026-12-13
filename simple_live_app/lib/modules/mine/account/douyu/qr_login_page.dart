import "package:flutter/material.dart";
import "package:get/get.dart";
import "package:qr_flutter/qr_flutter.dart";
import "package:simple_live_app/app/app_style.dart";
import "package:simple_live_app/modules/mine/account/douyu/qr_login_controller.dart";

class DouyuQRLoginPage extends GetView<DouyuQRLoginController> {
  const DouyuQRLoginPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("斗鱼扫码登录")),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Center(
            child: Obx(() {
              if (controller.qrStatus.value == DouyuQRStatus.loading) {
                return const CircularProgressIndicator();
              }
              if (controller.qrStatus.value == DouyuQRStatus.failed) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 72),
                    AppStyle.vGap12,
                    Text(controller.message.value, textAlign: TextAlign.center),
                    TextButton(
                      onPressed: controller.loadQRCode,
                      child: const Text("重试"),
                    ),
                  ],
                );
              }
              if (controller.qrStatus.value == DouyuQRStatus.expired) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.qr_code_2, size: 72),
                    AppStyle.vGap12,
                    const Text("二维码已过期"),
                    TextButton(
                      onPressed: controller.loadQRCode,
                      child: const Text("刷新二维码"),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  ClipRRect(
                    borderRadius: AppStyle.radius12,
                    child: QrImageView(
                      data: controller.qrcodeUrl.value,
                      version: QrVersions.auto,
                      backgroundColor: Colors.white,
                      size: 220.0,
                      padding: AppStyle.edgeInsetsA12,
                    ),
                  ),
                  AppStyle.vGap12,
                  Text(controller.message.value, textAlign: TextAlign.center),
                  if (controller.qrStatus.value == DouyuQRStatus.scanned)
                    const Padding(
                      padding: AppStyle.edgeInsetsT8,
                      child: Text(
                        "请在斗鱼手机 App 中确认登录",
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: controller.loadQRCode,
                    icon: const Icon(Icons.refresh),
                    label: const Text("刷新二维码"),
                  ),
                ],
              );
            }),
          ),
          const Padding(
            padding: AppStyle.edgeInsetsA24,
            child: Text(
              "请使用斗鱼手机 App 扫码并在手机上确认登录。\n登录信息只保存在本机，不会上传或写入日志。",
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
