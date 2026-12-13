# 目标

在主 App 中补齐斗鱼官方扫码登录，体验对齐现有哔哩哔哩扫码登录：账号管理进入斗鱼账号后，未登录时可选择扫码登录或手动 Cookie 登录，扫码成功后取得包含 HttpOnly 登录字段的完整播放 Cookie 并持久化、立即注入 `DouyuSite.cookie`，重启后自动恢复，退出登录回到匿名请求。

同时扩展直播间现有 `showDebugInfo()` 播放信息面板：桌面端在播放器区域右键直接打开同一个面板，展示当前视频流、音频流和流来源参数；切换清晰度或线路后再次打开应反映新流。面板字段拿不到时显示「未知」，播放地址中的 token 不得显示。

# 范围

- 斗鱼扫码登录只覆盖主 App（Android/iOS/Windows/macOS/Linux）与必要的 `simple_live_core`；`simple_live_tv_app` 不在本轮范围。
- 账号管理「斗鱼直播」入口：未配置时不直接弹 Cookie 输入，而是同时提供「扫码登录」与「Cookie 登录」；已配置时提供重新扫码、手动 Cookie 与退出/清除。
- 新增斗鱼扫码页面：展示二维码与加载中、未扫描、已扫描待确认、已过期、失败五种状态；过期和失败可刷新/重试；离开页面取消轮询。
- 扫码流程使用斗鱼 Passport 接口（did、生成二维码、轮询、确认）和 `safeAuth/iframe` 换取完整播放 Cookie；完整 Cookie 必须包含 `acf_auth`、`acf_jwt_token` 等 HttpOnly 登录字段，禁止只用 `document.cookie` 可见字段拼装。
- `DouyuAccountService` 负责斗鱼登录态的本机持久化、启动恢复、注入 `DouyuSite` 与退出清理；手动 Cookie 登录入口保留，现有粘贴方式不变。
- 所有斗鱼 Passport 请求使用独立、无全局日志拦截器的 HTTP 客户端；Cookie、LTP0、JWT、二维码授权结果不得出现在应用日志、测试日志、错误提示或 Toast 中。
- 在直播间画面区域（普通与全屏的播放器视频画面）右键打开「播放信息」；复用现有 `showDebugInfo()` 与 `Utils.showBottomSheet`，不新增第二个播放器或第二套信息面板。
- 面板按「视频 / 音频 / 流」分组展示：
  - 视频：编码、分辨率、FPS、码率、像素格式、解码方式；
  - 音频：编码、采样率、声道数（含声道布局）、码率；
  - 流：当前清晰度名称、rate、FLV/HLS、当前线路/CDN、播放地址主机与路径摘要（查询参数全部隐藏，长 token 片段脱敏）。
- 清晰度/线路切换后，面板数据从当前 `LiveRoomController` 状态与 `player.state` 实时读取，不缓存旧值；拿不到的字段统一显示「未知」。
- 右键不得影响现有左键单击显示/隐藏控制栏、双击全屏、上下滑调音量/亮度等手势；手机端在播放器右上角增加圆形「i」详情按钮，点击打开同一个播放信息面板；现有长按关注列表保持不变。
- 测试范围：
  - core 增加斗鱼扫码会话与 safeAuth Cookie 交换的单元测试（JSONP、状态码、过期、缺失 LTP0、Cookie 解析、日志无敏感值）；
  - app 增加扫码控制器状态机测试（加载/未扫描/已扫码/过期/失败/刷新）与播放信息格式化测试（码率、FPS、URL 脱敏）；
  - 保留现有 `douyu_account_service_test.dart` 并通过，覆盖手动 Cookie 与清除。

## 目录结构

### 新建

- simple_live_core/lib/src/scripts/douyu_passport_login.dart — 斗鱼 Passport 扫码会话（did、生成二维码、轮询、确认）、Cookie jar、safeAuth 换取完整播放 Cookie、JWT 过期判断；独立 Dio，不接日志拦截器。
- simple_live_core/test/douyu_passport_login_test.dart — 扫码状态、JSONP 解析、过期、safeAuth Cookie 组合、日志与错误信息不含敏感值的单元测试。
- simple_live_app/lib/modules/mine/account/douyu/qr_login_controller.dart — 斗鱼扫码页面状态机与轮询控制，可注入会话工厂用于测试。
- simple_live_app/lib/modules/mine/account/douyu/qr_login_page.dart — 斗鱼扫码页面，复用 B 站扫码页布局与 `qr_flutter`。
- simple_live_app/test/douyu_qr_login_controller_test.dart — 扫码状态机、过期刷新、失败重试与成功保存的控制器测试（使用假会话）。
- simple_live_app/lib/modules/live_room/player/player_debug_info.dart — 播放信息格式化辅助（码率/FPS/声道/流格式/URL 脱敏），供 `showDebugInfo()` 使用。
- simple_live_app/test/player_debug_info_test.dart — 播放信息格式化与 URL 脱敏单元测试。

### 修改

- simple_live_core/lib/simple_live_core.dart — 导出斗鱼 Passport 扫码/登录 API。
- simple_live_core/lib/src/model/live_play_url.dart — 增加可选线路名列表，用于展示当前 CDN；保持既有构造调用兼容。
- simple_live_core/lib/src/douyu_site.dart — `getPlayUrls` 回传与地址一一对应的 CDN 线路名。
- simple_live_app/lib/services/douyu_account_service.dart — 增加 `dy_did`/LTP0 持久化、扫码登录保存、启动恢复与可选的过期续期、退出清理全部登录凭据。
- simple_live_app/lib/services/local_storage_service.dart — 增加斗鱼 `dy_did`、LTP0 存储键；沿用现有 Cookie/Token 日志脱敏。
- simple_live_app/lib/modules/mine/account/account_page.dart — 斗鱼账号项展示扫码/手动配置/已登录状态。
- simple_live_app/lib/modules/mine/account/account_controller.dart — 斗鱼账号底部菜单：扫码登录、Cookie 登录、退出/清除。
- simple_live_app/lib/routes/route_path.dart — 新增斗鱼扫码登录路由常量。
- simple_live_app/lib/routes/app_pages.dart — 注册斗鱼扫码页面与控制器。
- simple_live_app/lib/modules/live_room/player/player_controller.dart — 扩展 `showDebugInfo()` 为视频/音频/流分组格式化，并暴露可覆写的流信息 getter。
- simple_live_app/lib/modules/live_room/player/player_controls.dart — 普通与全屏播放器手势层增加 `onSecondaryTap` 打开同一面板；手机端增加右上角圆形「i」详情按钮，长按关注列表不变。
- simple_live_app/lib/modules/live_room/live_room_controller.dart — 维护当前线路 CDN 名称，向 `showDebugInfo()` 提供清晰度、rate、线路与当前播放地址。

### 删除

无

### 明确不建

- 不新增 TV 端扫码页面或斗鱼账号设置 — 用户确认本轮先覆盖主 App，TV 后续单独 change。
- 不新增第二套播放器、第二套播放信息模型或独立调试窗口 — 统一扩展现有 `showDebugInfo()`。
- 不新增密码登录、短信登录、实名、支付或任何写操作 — 本轮仅只读登录与播放信息。
- 不引入新的二维码/存储/网络依赖 — 沿用 `qr_flutter`、`get`、`dio`、`hive`。
- 不修改 B 站扫码登录页面、轮询与账号行为 — 只参考其结构。

# 非目标

- 不做斗鱼账号资料页、昵称/头像拉取、账号切换或多账号管理。
- 不做 Cookie 云同步/导出，不把 Cookie 写入仓库、代码、测试快照或日志。
- 不修改直播间播放协议、清晰度获取逻辑与 FLV 续流算法。
- 不改变现有播放器左键、双击、上下滑手势的语义。
- 不覆盖 4K 或其他平台的特殊档位验证；只要求斗鱼 2K 在登录后可见可播。

# 关键决定

- 扫码会话放在 `simple_live_core`，使用私有 `Dio` 实例，不经过 app/core 的日志拦截器；页面只依赖控制器与会话抽象，便于无网络单测。
- 登录成功判定以 safeAuth 返回的 Set-Cookie 中同时存在 `acf_auth` 与 `acf_jwt_token` 为准；缺失即视为登录凭据未生效，不保存半套 Cookie。
- 「当前线路/CDN」通过扩展 `LivePlayUrl` 的可选 `lineNames` 传递，避免从播放地址猜测 CDN；无线路名时显示「线路N」。
- 播放信息中的播放地址只展示主机与脱敏路径，查询参数一律不显示；URL 摘要格式化保持纯函数并有单测。
- Q1（用户确认 A）：扫码成功后额外持久化 `dy_did` 与 LTP0，并在播放 Cookie 临近过期时自动调用 safeAuth 续期；两项凭据只保存在本机，沿用现有日志脱敏。
- Q2（用户确认）：手机端不改长按；在播放器右上角增加圆形「i」详情按钮，点击打开与桌面右键相同的播放信息面板。

# 验收示例

- A1：在账号管理点击「斗鱼直播」→「扫码登录」，页面显示可扫描二维码；用斗鱼手机 App 扫码确认后，应用取得包含 `acf_auth`、`acf_jwt_token` 的完整播放 Cookie，通过 `DouyuAccountService` 持久化并立即注入 `DouyuSite.cookie`；杀掉并重启应用后 `DouyuSite.cookie` 仍自动恢复。
- A2：已在账号管理中保存斗鱼登录后，执行退出/清除会让 `DouyuSite.cookie` 与本地持久化 Cookie 清空，后续请求恢复匿名；手动「Cookie 登录」入口仍存在且可保存/覆盖 Cookie。
- A3：斗鱼扫码状态机与过期/刷新/失败处理有自动化测试并通过；完整 HTTP 日志模式下运行扫码会话，日志、测试输出与错误提示中不出现 Cookie、LTP0、JWT 或二维码授权结果明文。
- A4：在直播间画面区域右键、手机端点击播放器右上角圆形「i」按钮，均可打开现有「播放信息」面板；面板展示视频编码、分辨率、FPS、码率/像素格式/解码方式与音频编码、采样率、声道、码率及当前清晰度、rate、FLV/HLS、线路/CDN、脱敏地址；切换清晰度或线路后再次打开显示新流的参数，缺失字段显示「未知」；左键单击控制栏、双击全屏、上下滑调音量/亮度、长按关注列表行为不回归。
- A5：扫码登录后进入有 2K 的斗鱼直播间（优先 6657，真实房间 6979222），清晰度列表出现「2K超高清」；选择后播放器实际播放 2560×1440、约 60fps 的视频流，可用 ffprobe 或播放信息面板参数佐证。
- A6：`simple_live_core` 测试、`simple_live_app` 测试全部通过；core/app 静态分析 0 error、0 warning（既有 Flutter 3.50 material/cupertino 弃用 info 按既有问题记录，不计入）；Windows release 构建成功并产出可执行文件；Android 构建产出 APK 文件。

# 验证期望

- 扫码实测必须由用户本人用斗鱼手机 App 完成；到扫码确认步骤时暂停并请用户接管，不索要账号密码。
- 扫码成功后的 Cookie 只在本机验证与临时脚本中使用，不写入仓库、不进入测试日志；验证脚本读取本机 Hive 时不得打印 Cookie。
- 真实 2K 验证优先使用 6657（真实 6979222）；如房间未开播，记录实际状态并等待用户确认可替代房间。
- 所有构建与测试命令实际执行，验收报告记录命令与结果；无法执行的项明确标记原因，不用推测代替证据。
