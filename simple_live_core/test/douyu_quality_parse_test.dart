import "package:simple_live_core/simple_live_core.dart";
import "package:test/test.dart";

void main() {
  test("解析清晰度保留 2K 档与接口顺序，并将 scdn 线路放到最后", () {
    final qualities = DouyuSite.parsePlayQualities({
      "cdnsWithName": [
        {"cdn": "scdntest"},
        {"cdn": "ws-h5"},
        {"cdn": "tct-h5"},
      ],
      "multirates": [
        {"name": "2K超高清", "rate": 15, "bit": 14000},
        {"name": "原画1080P60", "rate": 0, "bit": 17253},
        {"name": "蓝光8M", "rate": 8, "bit": 8000},
      ],
    });

    expect(qualities.map((item) => item.quality).toList(), [
      "2K超高清",
      "原画1080P60",
      "蓝光8M",
    ]);

    final twoK = qualities.first.data as DouyuPlayData;
    expect(twoK.rate, 15);
    expect(twoK.cdns, ["ws-h5", "tct-h5", "scdntest"]);

    final typeOnly = DouyuSite.parsePlayQualities({
      "cdnsWithName": [
        {"cdn": "ws-h5"},
      ],
      "multirates": [
        {"name": "2K超高清", "type": 15},
      ],
    });
    expect((typeOnly.single.data as DouyuPlayData).rate, 15);
  });
}
