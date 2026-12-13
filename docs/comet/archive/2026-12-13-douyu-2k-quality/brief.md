# 目标

为斗鱼直播补齐 2K 超高清画质：在 simple_live_core 接入斗鱼新版取流接口（getH5PlayV1）与基于 `enc_data/auth` 的签名，在主 App 增加可持久化的斗鱼 Cookie 配置。配置有效登录 Cookie 后，斗鱼返回的「2K超高清」（rate=15）应出现在清晰度列表并可播放真实 2560×1440@60fps 流；匿名状态下保持现有可用画质且不虚标 2K。

# 范围

- 仅改动 simple_live_core 的斗鱼取流与主 App（simple_live_app）的账号配置；TV 端不改。
- 斗鱼清晰度读取与播放地址统一走 `https://www.douyu.com/lapi/live/getH5PlayV1/{roomId}`；请求携带 `enc_data/tt/did/auth/cdn/ver=Douyu_new/rate/hevc=0/fa=0/ive=0`。
- `DouyuSite` 增加 Cookie 输入；有 Cookie 时随请求发送完整 Cookie，并从 `acf_did`/`dy_did` 取值作为签名设备号；无 Cookie 时保持匿名请求。
- 清晰度列表按接口 `multirates` 顺序展示（含「2K超高清」rate=15、「原画1080P60」rate=0 等）；取播地址按所选档位的 `rate` 请求，2K 档实际请求 rate=15。
- FLV 续流中继的 `renewUrl` 改为使用同一套 V1 签名重新取址，保证 2K 档续流仍可用。
- 主 App 的账号管理新增「斗鱼直播」Cookie 配置入口（手动粘贴完整 Cookie、可清除），配置持久化于本机并注入 `DouyuSite`；不实现扫码登录。

## 目录结构

### 新建

- simple_live_core/lib/src/scripts/douyu_play_auth.dart — 封装斗鱼 V1 取流所需的加密参数获取、MD5 签名、Cookie/DID 归一化与请求头构造。
- simple_live_core/test/douyu_play_auth_test.dart — 覆盖签名与请求参数构造的确定性单元测试。
- simple_live_core/test/douyu_quality_parse_test.dart — 覆盖清晰度列表解析（2K超高清/原画/蓝光档位与 CDN 排序）的单元测试。
- simple_live_app/lib/services/douyu_account_service.dart — 斗鱼 Cookie 的读取、持久化、清除并注入 DouyuSite。

### 修改

- simple_live_core/lib/src/douyu_site.dart — 改用 V1 接口读取清晰度与播放地址；增加 Cookie 字段；`renewPlayUrl` 走 V1 签名。
- simple_live_app/lib/services/local_storage_service.dart — 新增斗鱼 Cookie 存储键。
- simple_live_app/lib/main.dart — 初始化 DouyuAccountService。
- simple_live_app/lib/modules/mine/account/account_page.dart — 启用斗鱼账号项，展示配置状态。
- simple_live_app/lib/modules/mine/account/account_controller.dart — 增加斗鱼 Cookie 粘贴/清除交互。

### 删除

无

### 明确不建

- 不新增斗鱼扫码登录、账号信息校验或 Passport 自动续期 — 本轮只做手动 Cookie 配置，降低实现与验证风险。
- 不修改 simple_live_tv_app — 用户确认本轮范围为手机/Windows 主 App，TV 后续单独提 change。
- 不新增独立播放器或清晰度缓存服务 — 沿用现有 LivePlayQuality/LivePlayUrl 与播放器切换逻辑，避免重复造轮子。

# 非目标

- 不改变其他直播平台（B站/虎牙/抖音）的取流与清晰度行为。
- 不实现 4K 档的专门 UI/验证；接口若返回 4K 档则按现有列表展示，但不作为本轮验收目标。
- 不做斗鱼 Cookie 的自动刷新、扫码登录或账号同步。
- 不改变 FLV 续流中继的拼接算法，只更换其续期取址的签名实现。

# 关键决定

- Q1 工作区：新 worktree（comet/douyu-2k-quality），与现有未跟踪文件隔离。
- Q2 2K 接入：接入斗鱼 Cookie + `getH5PlayV1`（用户确认 A）。理由：实测匿名请求只有「原画1080P60」，完整登录 Cookie 才会在 `multirates` 中返回「2K超高清」rate=15；V1 的 `enc_data/auth` 签名是当前网页播放器使用的路径。
- Q3 范围：主 App（手机/Windows），TV 不改（用户确认 A）。
- Q4 实测：使用用户 Ego 浏览器登录态得到的完整 Cookie，在 6657/6979222 房验证（用户确认 A）。
- 实测事实：`rate=15` 返回 `6979222rWIwEVZK5_20000.flv`，ffprobe 为 2560×1440、60fps、h264；`rate=0` 为 1920×1080、60fps；匿名 `rate=-1` 只有 1080p30/蓝光4M。

# 验收示例

- A1：带有效斗鱼 Cookie 时，6657（真实房间 6979222）的 `getPlayQualites` 返回的列表中包含「2K超高清」，且该档位 `rate` 为 15；无 Cookie 时同一房间列表不包含该档位。
- A2：带 Cookie 选择「2K超高清」后，`getPlayUrls` 返回的首条地址经 ffprobe 解析为 2560×1440、约 60fps 的视频流。
- A3：匿名路径（无 Cookie）仍能读取清晰度并取得可播放地址，不抛异常；列表不虚标 2K，最高档保持平台实际返回的「原画1080P60」/「蓝光」等档位。
- A4：主 App 账号管理可粘贴并保存斗鱼完整 Cookie，重启后 `DouyuSite.cookie` 自动恢复；清除后恢复匿名请求。
- A5：FLV 续流中继的 `renewUrl` 在 rate=15 的 2K 档上重新签名并返回新地址，既有续流单元测试全部通过。
- A6：core 单元测试全量通过、三个包的静态分析（dart analyze / flutter analyze）零问题、Windows release 构建成功。

# 验证期望

- 必须执行一次带真实登录 Cookie 的 live smoke：6657 房（真实 rid 6979222）读到「2K超高清」，并用 ffprobe 对 `getPlayUrls` 返回地址确认 2560×1440 / 60fps。
- 必须执行匿名对照：同一房间无 Cookie 时列表不包含「2K超高清」，播放地址仍可用。
- Cookie 只在本机临时环境变量/临时文件中使用，不写入仓库、不写入测试日志、不提交。
- Windows release 构建成功作为原生可运行证据；TV 端不在本轮验证范围。
