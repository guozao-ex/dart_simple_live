import "dart:async";

import "package:get/get.dart";
import "package:simple_live_app/app/constant.dart";
import "package:simple_live_app/app/sites.dart";
import "package:simple_live_app/services/local_storage_service.dart";
import "package:simple_live_core/simple_live_core.dart";

class DouyuAccountService extends GetxService {
  static DouyuAccountService get instance => Get.find<DouyuAccountService>();

  DouyuAccountService({
    Future<String> Function(String did, String ltp0)? cookieRefresher,
  }) : _cookieRefresher = cookieRefresher ??
            ((did, ltp0) =>
                DouyuPassportAuth.fetchPlaybackCookie(did: did, ltp0: ltp0));

  final Future<String> Function(String did, String ltp0) _cookieRefresher;

  var cookie = "";
  var hasCookie = false.obs;
  String did = "";
  String ltp0 = "";

  int _generation = 0;
  bool _refreshing = false;

  @override
  void onInit() {
    cookie = LocalStorageService.instance.getValue(
      LocalStorageService.kDouyuCookie,
      "",
    );
    did = LocalStorageService.instance.getValue(
      LocalStorageService.kDouyuDid,
      "",
    );
    ltp0 = LocalStorageService.instance.getValue(
      LocalStorageService.kDouyuLtp0,
      "",
    );
    hasCookie.value = cookie.isNotEmpty;
    setSite();
    unawaited(refreshCookieIfNeeded());
    super.onInit();
  }

  void setSite() {
    var site = Sites.allSites[Constant.kDouyu]!.liveSite as DouyuSite;
    site.cookie = cookie;
  }

  static String normalizeCookie(String raw) {
    var value = raw.trim();
    if (value.toLowerCase().startsWith("cookie:")) {
      value = value.substring("cookie:".length).trim();
    }
    return value.replaceAll(RegExp(r"[\r\n]+"), " ").trim();
  }

  void setCookie(String cookie) {
    _generation += 1;
    this.cookie = normalizeCookie(cookie);
    did = "";
    ltp0 = "";
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyuCookie,
      this.cookie,
    );
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuDid, "");
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuLtp0, "");
    hasCookie.value = this.cookie.isNotEmpty;
    setSite();
  }

  /// 保存扫码登录换到的完整播放 Cookie、设备号与 LTP0。
  void savePassportLogin({
    required String cookie,
    required String did,
    required String ltp0,
  }) {
    _generation += 1;
    this.did = did.trim();
    this.cookie = _withDeviceCookie(cookie, this.did);
    this.ltp0 = ltp0.trim();
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyuCookie,
      this.cookie,
    );
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyuDid,
      this.did,
    );
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyuLtp0,
      this.ltp0,
    );
    hasCookie.value = this.cookie.isNotEmpty;
    setSite();
  }

  /// 播放 Cookie 过期时用 Passport 凭据换新；失败保留旧 Cookie。
  Future<bool> refreshCookieIfNeeded() async {
    if (_refreshing ||
        cookie.isEmpty ||
        did.isEmpty ||
        ltp0.isEmpty ||
        !DouyuPassportAuth.isCookieExpired(cookie)) {
      return false;
    }
    _refreshing = true;
    final generation = _generation;
    try {
      final refreshed = await _cookieRefresher(did, ltp0);
      if (refreshed.isEmpty || generation != _generation || cookie.isEmpty) {
        return false;
      }
      cookie = _withDeviceCookie(refreshed, did);
      LocalStorageService.instance.setValue(
        LocalStorageService.kDouyuCookie,
        cookie,
      );
      hasCookie.value = true;
      setSite();
      return true;
    } catch (_) {
      return false;
    } finally {
      _refreshing = false;
    }
  }

  void clearCookie() {
    _generation += 1;
    cookie = "";
    did = "";
    ltp0 = "";
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuCookie, "");
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuDid, "");
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuLtp0, "");
    hasCookie.value = false;
    setSite();
  }

  String _withDeviceCookie(String cookie, String deviceId) {
    var value = normalizeCookie(cookie);
    final did = deviceId.trim();
    if (value.isEmpty || did.isEmpty) {
      return value;
    }
    if (DouyuPassportAuth.cookieValue(value, "dy_did").isEmpty) {
      value = "$value; dy_did=$did";
    }
    if (DouyuPassportAuth.cookieValue(value, "acf_did").isEmpty) {
      value = "$value; acf_did=$did";
    }
    return value.trim();
  }
}
