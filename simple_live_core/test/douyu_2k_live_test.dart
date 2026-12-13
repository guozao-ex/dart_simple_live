import "dart:io";

import "package:simple_live_core/simple_live_core.dart";
import "package:test/test.dart";

final bool _enabled = Platform.environment["RUN_DOUYU_2K_LIVE"] == "1";
final String _cookie = Platform.environment["DOUYU_COOKIE"] ?? "";
final String _roomId = Platform.environment["DOUYU_2K_ROOM"] ?? "6979222";
final String _urlFile = Platform.environment["DOUYU_2K_URL_FILE"] ?? "";

void main() {
  setUpAll(() {
    CoreLog.enableLog = false;
    CoreLog.requestLogType = RequestLogType.none;
  });

  test(
    "登录态读取 2K超高清 并取得真实 2K 播放地址",
    () async {
      final site = DouyuSite()..cookie = _cookie;
      final detail = await site.getRoomDetail(roomId: _roomId);
      expect(detail.status, isTrue, reason: "房间 $_roomId 当前未开播");

      final qualities = await site.getPlayQualites(detail: detail);
      print("斗鱼可用清晰度：${qualities.map((e) => e.quality).join(" / ")}");
      final twoK = qualities.where((item) => item.quality == "2K超高清").toList();
      expect(twoK, hasLength(1));
      expect((twoK.first.data as DouyuPlayData).rate, 15);

      final playUrl = await site.getPlayUrls(
        detail: detail,
        quality: twoK.first,
      );
      expect(playUrl.urls, isNotEmpty);
      final renewed = await playUrl.renewUrl?.call(0);
      expect(renewed, isNotNull);
      expect(renewed, isNotEmpty);
      expect(renewed, isNot(playUrl.urls.first));
      if (_urlFile.isNotEmpty) {
        await File(_urlFile).writeAsString(playUrl.urls.first);
      }
    },
    skip: !_enabled
        ? "需要真实平台接口：设置 RUN_DOUYU_2K_LIVE=1 后运行"
        : (_cookie.isEmpty ? "需要 DOUYU_COOKIE" : null),
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    "匿名对照：不返回 2K档且仍能取得播放地址",
    () async {
      final site = DouyuSite();
      final detail = await site.getRoomDetail(roomId: _roomId);
      expect(detail.status, isTrue, reason: "房间 $_roomId 当前未开播");

      final qualities = await site.getPlayQualites(detail: detail);
      expect(qualities.any((item) => item.quality == "2K超高清"), isFalse);
      final playUrl = await site.getPlayUrls(
        detail: detail,
        quality: qualities.first,
      );
      expect(playUrl.urls, isNotEmpty);
    },
    skip: !_enabled ? "需要真实平台接口：设置 RUN_DOUYU_2K_LIVE=1 后运行" : null,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
