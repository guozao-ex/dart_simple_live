import "package:simple_live_app/app/constant.dart";
import "package:simple_live_app/app/sites.dart";
import "package:simple_live_app/modules/live_room/live_room_controller.dart";
import "package:flutter_test/flutter_test.dart";
import "package:simple_live_app/modules/live_room/player/player_debug_info.dart";
import "package:simple_live_core/simple_live_core.dart";

void main() {
  test("码率、FPS、采样率与声道格式化", () {
    expect(PlayerDebugInfo.formatBitrate(2500000), "2.5 Mbps");
    expect(PlayerDebugInfo.formatBitrate(128000), "128 kbps");
    expect(PlayerDebugInfo.formatBitrate(null), "未知");
    expect(PlayerDebugInfo.formatFps(59.94), "59.94");
    expect(PlayerDebugInfo.formatFps(60.0), "60");
    expect(PlayerDebugInfo.formatFps(null), "未知");
    expect(PlayerDebugInfo.formatSampleRate(48000), "48 kHz");
    expect(PlayerDebugInfo.formatSampleRate(44100), "44100 Hz");
    expect(PlayerDebugInfo.formatChannels(2, "stereo"), "2 声道（stereo）");
    expect(PlayerDebugInfo.formatChannels(null, null), "未知");
  });

  test("流格式与分辨率", () {
    expect(PlayerDebugInfo.streamFormat("https://a.com/live/x.flv"), "FLV");
    expect(PlayerDebugInfo.streamFormat("https://a.com/live/x.m3u8"), "HLS");
    expect(PlayerDebugInfo.streamFormat("https://a.com/live/x"), "未知");
    expect(PlayerDebugInfo.formatResolution(2560, 1440), "2560x1440");
    expect(PlayerDebugInfo.formatResolution(null, 1440), "未知");
  });

  test("播放地址摘要隐藏查询参数并脱敏长 token 片段", () {
    final summary = PlayerDebugInfo.summarizeStreamUrl(
      "https://hw-v.douyucdn.cn/live/6979222_key.flv?wsSecret=secret&token=abc",
    );
    expect(summary, "hw-v.douyucdn.cn/live/6979222_key.flv");
    expect(summary, isNot(contains("wsSecret")));
    expect(summary, isNot(contains("token")));

    final longToken = PlayerDebugInfo.summarizeStreamUrl(
      "https://cdn.example.com/live/abcdefghijklmnopqrstuvwxyz123456.flv?x=1",
    );
    expect(longToken, "cdn.example.com/live/***");
    expect(longToken, isNot(contains("abcdefghijklmnopqrstuvwxyz")));
    expect(
      PlayerDebugInfo.summarizeStreamUrl(
        "http://127.0.0.1:12345/live/x.flv",
        localRelay: true,
      ),
      "127.0.0.1:12345/live/x.flv（本机续流）",
    );
  });

  test("播放信息从当前清晰度、线路与播放地址读取", () {
    final controller = LiveRoomController(
      pSite: Sites.allSites[Constant.kDouyu]!,
      pRoomId: "6979222",
    );
    controller.qualites.add(
      LivePlayQuality(
        quality: "2K超高清",
        data: DouyuPlayData(15, const ["hw-h5"]),
      ),
    );
    controller.currentQuality = 0;
    controller.currentQualityInfo.value = "2K超高清";
    controller.playUrls.add("https://hw-v.douyucdn.cn/live/6979222.flv");
    controller.playLineNames.add("hw-h5");
    controller.currentLineIndex = 0;
    controller.currentLineInfo.value = "线路1";

    expect(controller.debugQualityName, "2K超高清");
    expect(controller.debugQualityRate, "15");
    expect(controller.debugLineName, "线路1（hw-h5）");
    expect(
      controller.debugPlayUrl,
      "https://hw-v.douyucdn.cn/live/6979222.flv",
    );
  });
}
