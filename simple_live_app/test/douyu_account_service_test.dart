import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:get/get.dart";
import "package:hive/hive.dart";
import "package:simple_live_app/app/constant.dart";
import "package:simple_live_app/app/sites.dart";
import "package:simple_live_app/services/douyu_account_service.dart";
import "package:simple_live_app/services/local_storage_service.dart";
import "package:simple_live_core/simple_live_core.dart";

String _jwt({required int exp}) {
  String encode(Object value) {
    return base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll("=", "");
  }

  return "${encode({"alg": "none"})}.${encode({"exp": exp})}.signature";
}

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
    final site = Sites.allSites[Constant.kDouyu]!.liveSite as DouyuSite;

    const keyA = "alpha";
    const keyB = "beta";
    const rawCookie = " Cookie: $keyA=one; $keyB=two";
    const expected = "$keyA=one; $keyB=two";
    service.setCookie(rawCookie);
    expect(service.cookie, expected);
    expect(service.hasCookie.value, isTrue);
    expect(site.cookie, service.cookie);
    expect(
      LocalStorageService.instance.getValue(
        LocalStorageService.kDouyuCookie,
        "",
      ),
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

  test("扫码登录保存 dy_did/LTP0、过期续期与退出清理", () async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiredCookie = "acf_jwt_token=${_jwt(exp: now - 1)}; dy_did=old";
    final refreshedCookie =
        "acf_jwt_token=${_jwt(exp: now + 3600)}; dy_did=device-id";
    var refreshCalls = 0;
    await Get.put(LocalStorageService()).init();
    Get.delete<DouyuAccountService>(force: true);
    Get.put(
      DouyuAccountService(
        cookieRefresher: (did, ltp0) async {
          refreshCalls += 1;
          expect(did, "device-id");
          expect(ltp0, "ltp0-secret");
          return refreshedCookie;
        },
      ),
    );

    final service = DouyuAccountService.instance;
    final site = Sites.allSites[Constant.kDouyu]!.liveSite as DouyuSite;
    service.savePassportLogin(
      cookie: expiredCookie,
      did: "device-id",
      ltp0: "ltp0-secret",
    );
    expect(service.did, "device-id");
    expect(service.ltp0, "ltp0-secret");
    expect(
      LocalStorageService.instance.getValue(LocalStorageService.kDouyuLtp0, ""),
      "ltp0-secret",
    );
    expect(
      LocalStorageService.instance.getValue(LocalStorageService.kDouyuDid, ""),
      "device-id",
    );

    expect(await service.refreshCookieIfNeeded(), isTrue);
    expect(refreshCalls, 1);
    expect(service.cookie, contains(refreshedCookie));
    expect(
      DouyuPassportAuth.cookieValue(service.cookie, "acf_did"),
      "device-id",
    );
    expect(site.cookie, service.cookie);

    final expectedCookie = service.cookie;
    await Hive.close();
    Get.reset();
    await Get.put(LocalStorageService()).init();
    Get.put(DouyuAccountService(cookieRefresher: (_, __) async => "unused"));
    final restored = DouyuAccountService.instance;
    expect(restored.cookie, expectedCookie);
    expect(restored.did, "device-id");
    expect(restored.ltp0, "ltp0-secret");
    expect(site.cookie, expectedCookie);

    restored.clearCookie();
    expect(restored.cookie, isEmpty);
    expect(restored.did, isEmpty);
    expect(restored.ltp0, isEmpty);
    expect(site.cookie, isEmpty);
    expect(
      LocalStorageService.instance.getValue(
        LocalStorageService.kDouyuCookie,
        "",
      ),
      isEmpty,
    );
    expect(
      LocalStorageService.instance.getValue(LocalStorageService.kDouyuLtp0, ""),
      isEmpty,
    );
    expect(
      LocalStorageService.instance.getValue(LocalStorageService.kDouyuDid, ""),
      isEmpty,
    );
  });

  test("手动 Cookie 登录会清理旧的 Passport 凭据", () async {
    await Get.put(LocalStorageService()).init();
    Get.delete<DouyuAccountService>(force: true);
    Get.put(DouyuAccountService(cookieRefresher: (_, __) async => "unused"));
    final service = DouyuAccountService.instance;
    service.savePassportLogin(
      cookie: "a=1",
      did: "device-id",
      ltp0: "ltp0-secret",
    );
    service.setCookie("Cookie: manual=1");
    expect(service.cookie, "manual=1");
    expect(service.did, isEmpty);
    expect(service.ltp0, isEmpty);
    expect(
      LocalStorageService.instance.getValue(LocalStorageService.kDouyuLtp0, ""),
      isEmpty,
    );
  });
}
