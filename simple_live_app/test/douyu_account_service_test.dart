import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:get/get.dart";
import "package:hive/hive.dart";
import "package:simple_live_app/app/constant.dart";
import "package:simple_live_app/app/sites.dart";
import "package:simple_live_app/services/douyu_account_service.dart";
import "package:simple_live_app/services/local_storage_service.dart";
import "package:simple_live_core/simple_live_core.dart";

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp("simple_live_douyu_test_");
    Hive.init(tempDir.path);
  });

  tearDownAll(() async {
    await Get.deleteAll(force: true);
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test("斗鱼 Cookie 归一化、持久化、重启恢复与清除", () async {
    await Get.put(LocalStorageService()).init();
    Get.put(DouyuAccountService());

    final service = DouyuAccountService.instance;
    final site =
        Sites.allSites[Constant.kDouyu]!.liveSite as DouyuSite;

    const keyA = "alpha";
    const keyB = "beta";
    const rawCookie = " Cookie: $keyA=one; $keyB=two";
    const expected = "$keyA=one; $keyB=two";
    service.setCookie(rawCookie);
    expect(service.cookie, expected);
    expect(service.hasCookie.value, isTrue);
    expect(site.cookie, service.cookie);
    expect(
      LocalStorageService.instance
          .getValue(LocalStorageService.kDouyuCookie, ""),
      service.cookie,
    );

    Get.delete<DouyuAccountService>();
    Get.put(DouyuAccountService());
    expect(DouyuAccountService.instance.cookie, service.cookie);
    expect(site.cookie, service.cookie);

    DouyuAccountService.instance.clearCookie();
    expect(DouyuAccountService.instance.cookie, isEmpty);
    expect(DouyuAccountService.instance.hasCookie.value, isFalse);
    expect(site.cookie, isEmpty);
  });
}
