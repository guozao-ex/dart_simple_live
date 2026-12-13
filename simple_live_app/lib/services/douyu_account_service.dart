import "package:get/get.dart";
import "package:simple_live_app/app/constant.dart";
import "package:simple_live_app/app/sites.dart";
import "package:simple_live_app/services/local_storage_service.dart";
import "package:simple_live_core/simple_live_core.dart";

class DouyuAccountService extends GetxService {
  static DouyuAccountService get instance => Get.find<DouyuAccountService>();

  var cookie = "";
  var hasCookie = false.obs;

  @override
  void onInit() {
    cookie = LocalStorageService.instance.getValue(
      LocalStorageService.kDouyuCookie,
      "",
    );
    hasCookie.value = cookie.isNotEmpty;
    setSite();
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
    this.cookie = normalizeCookie(cookie);
    LocalStorageService.instance.setValue(
      LocalStorageService.kDouyuCookie,
      this.cookie,
    );
    hasCookie.value = this.cookie.isNotEmpty;
    setSite();
  }

  void clearCookie() {
    cookie = "";
    LocalStorageService.instance.setValue(LocalStorageService.kDouyuCookie, "");
    hasCookie.value = false;
    setSite();
  }
}
