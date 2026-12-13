import 'package:simple_live_core/src/scripts/douyu_play_auth.dart';
import 'package:test/test.dart';

void main() {
  group("DouyuPlayAuth", () {
    test("buildAuth 与斗鱼网页端算法一致", () {
      expect(
        DouyuPlayAuth.buildAuth(
          key: "test-key",
          randStr: "test-rand",
          encTime: 1,
          isSpecial: 0,
          roomId: "6979222",
          timestamp: 1700000000,
        ),
        "985de577e770812840a38b3bc12470e5",
      );
      expect(
        DouyuPlayAuth.buildAuth(
          key: "test-key",
          randStr: "test-rand",
          encTime: 2,
          isSpecial: 0,
          roomId: "6979222",
          timestamp: 1700000000,
        ),
        "d8a0e67d0abbee097dce9e030931effc",
      );
      expect(
        DouyuPlayAuth.buildAuth(
          key: "test-key",
          randStr: "test-rand",
          encTime: 1,
          isSpecial: 1,
          roomId: "6979222",
          timestamp: 1700000000,
        ),
        "02c55e21de57456b5538ca28921a27d8",
      );
    });

    test("buildQuery 保留 2K rate 与固定参数", () {
      final query = DouyuPlayAuth.buildQuery(
        encData: "enc-data",
        key: "test-key",
        randStr: "test-rand",
        encTime: 1,
        isSpecial: 0,
        roomId: "6979222",
        timestamp: 1700000000,
        rate: 15,
        cdn: "hw-h5",
        did: "did-1",
      );
      final params = Uri.splitQueryString(query);
      expect(params["rate"], "15");
      expect(params["ver"], ["Douyu", "new"].join("_"));
      expect(params["hevc"], "0");
      expect(params["fa"], "0");
      expect(params["ive"], "0");
      expect(params["cdn"], "hw-h5");
      expect(params["enc_data"], "enc-data");
      expect(params["tt"], "1700000000");
      expect(params["did"], "did-1");
      expect(params["auth"], "985de577e770812840a38b3bc12470e5");
    });

    test("Cookie 归一化与设备号提取", () {
      expect(
        DouyuPlayAuth.normalizeCookie(" Cookie: a=1; b=2\r\n"),
        "a=1; b=2",
      );
      expect(DouyuPlayAuth.didFromCookie("dy_did=old; acf_did=new"), "new");
      expect(DouyuPlayAuth.didFromCookie("dy_did=old"), "old");
      expect(DouyuPlayAuth.didFromCookie(""), DouyuPlayAuth.defaultDid);
      expect(DouyuPlayAuth.cookieValue("a=b=c; x=y", "a"), "b=c");
    });
  });
}
