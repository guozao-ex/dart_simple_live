# 斗鱼扫码登录（douyu-qr-login）

## 目的

让主 App 的斗鱼账号支持官方 Passport 扫码登录，体验对齐哔哩哔哩扫码登录：用户在账号管理中可选择扫码或手动 Cookie 登录；扫码成功后取得包含 HttpOnly 登录字段的完整播放 Cookie，在本机持久化并立即注入 `DouyuSite`，应用重启后自动恢复，退出后回到匿名。登录凭据只在本机使用，任何日志、测试输出和错误提示都不得出现 Cookie、LTP0、JWT 或二维码授权结果。

## 行为要求

### 账号管理入口

- 账号管理「斗鱼直播」项展示登录状态：未登录提示「扫码登录 / 手动配置」；已登录显示已保存状态与字符数。
- 点击未登录的斗鱼项打开账号操作面板，至少包含「扫码登录」和「Cookie 登录」两个入口；点击已登录的斗鱼项额外提供「退出登录/清除」。
- 退出/清除需要用户确认；确认后清空播放 Cookie、`dy_did`、LTP0 与本地持久化，并立即把 `DouyuSite.cookie` 置空，后续请求按匿名处理。
- 原有手动 Cookie 登录入口必须保留：支持粘贴完整 Cookie（允许带 `Cookie:` 前缀并归一化），保存后立即注入 `DouyuSite.cookie`。

### 扫码页面

- 进入斗鱼扫码页自动请求二维码；页面展示二维码与说明「使用斗鱼手机 App 扫码」。
- 状态至少覆盖：加载中、未扫描、已扫描待确认、已过期、失败；已扫描时提示「请在手机上确认登录」，过期/失败时显示可点击的「刷新二维码/重试」。
- 页面关闭或刷新时取消计时器与进行中的扫码会话，旧会话的迟到结果不得影响新会话。
- 不在二维码页面显示任何 Cookie、LTP0、JWT 或授权 URL。

### Passport 扫码流程

- 先请求 `GET https://passport.douyu.com/lapi/did/api/get?client_id=1&callback=<cb>` 获取设备号，响应可能为 JSONP，必须解析出 `data.did` 并作为 `dy_did` Cookie。
- 使用 `dy_did` 请求 `POST https://passport.douyu.com/scan/generateCode`，表单参数 `client_id=1`、`isMultiAccount=0`，解析 `data.code` 与 `data.url`；缺少任一字段或 `error != 0` 视为失败。
- 每 2–3 秒轮询 `GET https://passport.douyu.com/japi/scan/auth?code=<key>&time=<ms>`：`error=-2` 为未扫描，`error=1` 为已扫描待确认，`error=-1` 为已过期，`error=0` 为已确认。
- 已确认时跟随响应 `data.url` 的确认地址，捕获 `Set-Cookie` 中的 `LTP0`（HttpOnly）；缺失 `LTP0` 或 `dy_did` 视为失败，不得保存半套凭据。
- 使用 `dy_did` 与 LTP0 请求 `https://passport.douyu.com/lapi/passport/iframe/safeAuth`（`client_id=1`、时间戳查询参数、JSONP callback），逐跳跟随 302 并累积每一跳的 `Set-Cookie`，得到完整播放 Cookie；结果至少包含 `acf_auth`，若同时下发 `acf_jwt_token` 则校验其过期时间，否则要求 `acf_uid` 与 `acf_auth` 同时存在，否则视为登录失败。
- 保存到 `DouyuSite` 的 Cookie 不得包含 LTP0；LTP0 只用于 Passport 续期。
- 所有 Passport 请求只允许 HTTPS 与 `douyu.com` 或其子域；重定向次数受限；使用独立 HTTP 客户端，不接入应用/核心库的请求日志拦截器，异常信息只包含固定中文提示。

### 持久化、恢复与续期

- `DouyuAccountService` 在本机持久化播放 Cookie、`dy_did` 与 LTP0（仅本机，不写入仓库/代码/测试快照）。
- 应用启动时恢复登录状态并立即注入 `DouyuSite.cookie`；重启后无需重新扫码即可继续使用已保存的 Cookie。
- 若播放 Cookie 的 JWT 已过期或缺少有效 `exp`，且本机存在 `dy_did` 与 LTP0，则调用 safeAuth 自动换新 Cookie；续期失败保留旧 Cookie，不清空登录状态，也不输出敏感错误。
- 手动 Cookie 登录保存新 Cookie 时，应清理旧的 `dy_did`/LTP0，避免旧凭据串用；Cookie 为空时按退出处理。
- 本地存储日志对 Cookie/Token 类键继续脱敏，任何新增存储键也必须被现有脱敏规则覆盖。

### 安全边界

- Cookie、LTP0、JWT、二维码授权结果不得出现在 `Log`、`CoreLog`、测试日志、Toast、对话框或异常消息中。
- 不实现密码登录、短信登录、实名认证、支付或任何写操作。
- 不修改 B 站扫码登录的页面、轮询与账号行为。

### 平台边界

- 扫码登录覆盖主 App 的手机与桌面构建；`simple_live_tv_app` 不新增页面、不改变现有行为。
- 核心库新增能力对其他平台保持兼容，默认匿名时行为不变。

## 场景

### Scenario: 扫码登录成功并跨重启保持

验收：A1

在账号管理点击「斗鱼直播」→「扫码登录」，页面显示可扫描二维码；使用斗鱼手机 App 扫码确认后，应用通过确认请求取得 HttpOnly `LTP0`，再经 safeAuth 取得包含 `acf_auth`、`acf_jwt_token` 的完整播放 Cookie，保存到本机并立即设置到 `DouyuSite.cookie`。终止并重启应用后，`DouyuSite.cookie` 仍自动恢复为同一登录态。

### Scenario: 退出登录与手动 Cookie 登录

验收：A2

已登录状态下在斗鱼账号面板执行退出并确认后，`DouyuSite.cookie`、本机播放 Cookie、`dy_did` 与 LTP0 全部清空，后续请求为匿名；账号面板仍提供「Cookie 登录」，可粘贴完整 Cookie 并保存生效。

### Scenario: 扫码状态机、过期刷新与日志脱敏

验收：A3

使用假会话驱动扫码控制器：加载中、未扫描、已扫描、已过期、失败状态与刷新重试均有自动化测试；在 `CoreLog.requestLogType=all` 的完整日志模式下执行扫码会话与 safeAuth Cookie 交换，日志、测试输出和错误提示中不出现 Cookie、LTP0、JWT、二维码授权结果的明文。

### Scenario: 登录后读取并播放斗鱼 2K

验收：A5

扫码登录成功后进入有 2K 档的斗鱼直播间（优先 6657，真实房间 6979222），`DouyuSite.getPlayQualites` 返回包含「2K超高清」的清晰度列表；选择该档位后播放器实际播放 2560×1440、约 60fps 的视频流，可用 ffprobe 或播放信息面板参数佐证。
