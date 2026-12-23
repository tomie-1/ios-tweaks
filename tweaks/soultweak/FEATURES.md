# SOUL 6.17–6.46 功能清单

按设置面板顺序排列。默认值适用于未设置该项的新安装。配置键采用常规无前缀命名（旧版 `soulfx_*` 键启动时自动迁移）。除列明文件的项目外，注册组都在 SoulTweak.m。分组是内部安装路径，一个开关可能涉及多个分组。

以下为静态检查结果。所有项目仍需真机验证，功能名称与新面板一致，不能据此判断实际效果。

## 聊天

|功能|键名|默认|注册组或文件|注意事项|
|---|---|---|---|---|
|骰子与猜拳|dice_enabled|关|dice|与选择面板联动，检查取消后能否重新弹出|
|语音自动转文字|auto_voice_text|关|autovoice|私聊已增加模型和消息 ID 核对，需快速滚动验证|
|消息时间|message_time|关|time|支持五种预设（含年到秒）+ 自定义格式及三种显示方式：仅原生时间条、精简气泡时间、每条完整显示|
|消息防撤回|anti_recall|关|recall / Features/RecallBadge.m|群聊已合并为单次注册，grouprecall 仍可单独跳过群聊；私聊标签已适配卡片底栏与各类消息锚点|
|超时撤回自己的消息|own_recall|关|ownrecall|未配置时关闭。仅允许首个签名相符的消息类，其他类型走原菜单|
|隐藏挚友邀请|no_close_friend|关|closefriend|仅匹配 6.17.0 的 `AudioMatchChatViewController`；6.46.0 已移除该原生类并迁移至 RN，安全跳过|
|放宽送礼限制|gift_free|关|limit / 启动同步|已移除固定偏移，改为基于 `_TtC3ACC19SOUserNewHomepageVC.followUserAction` 动态扫描指令，兼容 6.17.0 与 6.46.0|
|放宽礼仪分限制|etiquette_free|关|limit|与送礼共用注册组，需检查关闭时原行为|

## 状态

|功能|键名|默认|注册组或文件|注意事项|
|---|---|---|---|---|
|禁止已读回执|block_read|关|blockread|真机已验证有效|
|隐藏输入与访问状态|block_input|关|blockinput / blockview|输入与主页分两路独立注册，已解除对骰子分组的依赖|
|拦截私聊截屏上报|block_screenshot_audit|关|screenshotaudit / Features/ScreenshotAudit.m|拦截 6.46+ `_TtC15SoulPrivateChat26SOPCScreenshotAuditManager` 截屏审计（`chat/spam/snapshotCheck` 与 RN 弹窗），开关实时生效|
|回前台清理通知|clear_notif|关|Features/Notifications.m|已改为区分真正从后台切回与冷启动，不再因控制中心或系统弹窗关闭误触发|

## 分享

|功能|键名|默认|注册组或文件|注意事项|
|---|---|---|---|---|
|图片与视频无水印保存|save_nowm|关|wm|图像和视频共用开关，独立于分享|
|分享选项|share_home|关|share|主页和帖子共用部分分享组件，页面覆盖待验证|
|放宽选择数量|picker_free|关|picker|检查系统选择器和取消操作|
|阅后即焚多次查看|snap_unlock|关|snap / Features/SnapUnlock.m|已拆分独立模块并移除全局 NSURLSession Hook；源头拦截倒计时归零、视频播完（改循环重播）、退页及切后台焚毁，并支持右下角保存原图与原视频|

## 广告

|功能|键名|默认|注册组或文件|注意事项|
|---|---|---|---|---|
|跳过开屏广告|no_splash_ad|关|splash|与普通广告独立，检查冷启动|
|隐藏应用内广告|no_ads|关|ads / Features/AdPurify.m|已拆至独立模块并补齐 6.46+ 聊天/个人/搜索/信息流/加速弹窗广告视图与顶部/关注流广告位|
|界面净化|purify_ui|关|purify / Features/AdPurify.m|二级页按模块独立开关：全局活动/Furion 弹窗、广场悬浮球、聊天推荐引导、问问豚豚、星球福袋红点、关注页语聊房及星球 7 项卡片（含合并后的同城群/校园吧/实验室探索叠卡，兼容 Planet 5/6 与槽位自动重排）|

## 其他

|功能|键名|默认|注册组或文件|注意事项|
|---|---|---|---|---|
|隐藏青少年模式提示|no_teen_popup|关|teen|弹窗回调签名及后续页面流程待验证|
|关闭匹配音乐|mute_match_bgm|关|bgm|检查离开匹配页后其他音频播放|
|隐藏语音装扮提示|voice_unlock|关|voice|只看到隐藏视图，实际状态未确认|
|调试日志|debug_log|关|Core/Logger.m|统一控制系统和文件日志，默认关闭|

## 6.17.0 调用检查

REA 识别了 arm64 主程序。类分析后端不可用，以下结果来自对同一文件中 Objective-C 方法表和 ARM64 调用桩的静态解析。偏移相对于主程序镜像基址，仅列出直接引用，无法证明运行时分支。

- 设置网页的 getUrl（0x6a9bea4）会访问列表项 url。navView（0x6a9a228）含右侧按钮回调，需真机检查与原有按钮是否重叠。入口仍依赖网页 URL。
- 私聊已读方法（0x5e0b2c0）同时引用 sendSingleReadIMMessage:to: 和 clearUnreadCountWithId:。已移除未生效的自动标记已读，仅保留真机确认有效的禁止已读回执。
- 私聊语音刷新（0x5b8675c）读取 voiceIMModel.word，按钮方法（0x5b889ec）使用 convertAudioBtnBlock。基类 model（0x5e51070）读取 msgLayout。新逻辑无法确认当前模型、消息 ID 或回调时会跳过本次操作。
- 消息列表系统通知行 `_TtC12SoulChatList20SoulSystemNoticeCell`（`calculateLayout` 位于 `0x47959c4`）在测量副标题时传入 `maxHeight = DBL_MAX` 且仅做 `max(20.0, height)` 而无单行上限，遇到含换行符或折行的通知文本时 `contentFrame` 会膨胀到多行高度导致单行 `UILabel` 下沉错位；`Features/SystemNoticeLayoutFix.m`（注册组 `sysnoticefix`，无需额外开关）将其单行测量高度约束到 `ceil(font.lineHeight)`（不低于 20pt）。
- 私聊列表刷新中心 `SODCDisplayCenter` 的 `smoothReloadDisplayUI`、`forceReloadDisplayUI` 与 `reloadMsgLayout:` 虽设置了 `[CATransaction setDisableActions:YES]` 与 `UITableViewRowAnimationNone`，但未包裹 `[UIView performWithoutAnimation:]`，导致进聊顶部横幅触发表格刷新时出现 1 帧旧/新 cell 叠影；独立注册组 `chatreloadfix`（`SoulInstallChatReloadFixHooks`）为这三个无动画刷新方法补齐 `[UIView performWithoutAnimation:]`，不影响 `_displayUIDoAnimation`。
- 检查搜索与分组页显示相同的开关状态，清空搜索恢复当前分类。星环直接打开聊天，顶部切换五组，不需要先选择菜单。检查标题不重复、横屏按钮避开安全区，设置页星环可拖动且不会跟随到其他页面。首页、二级页和搜索键盘弹出时，点窗外关闭整个助手，点窗内空白不关闭。检查横竖屏、浅色及深色下标题的对比度。骰子和猜拳点击背景不应退出，取消后可重新打开，快速连点发送应只触发一次。

## 消息时间与界面验收

- 私聊个人主页分享卡片的更新方法位于镜像偏移 0x5f37f88。父类负责调整容器约束与状态图标。内容更新后再请求一次布局，重新读取当前模型。在两侧空间不足时，检查底栏时间是否避开说明文本和图标，再测上下空隙。没有足够空间时不覆盖卡片。
- 防撤回标签采用低对比度中性灰纯文字「已撤回」，固定优先居中放在消息头像正下方，与所有气泡、卡片内容、已读状态和消息时间天然零冲突；当头像隐藏或行底距极窄时再依次回退到卡片底栏、气泡下方、侧边或安全内角。关闭防撤回开关或复用 cell 时立即清理标签。
- 浮窗外能看到原页面，点空白或「完成」均可退出。点放大镜后分类栏变为搜索框，退出后恢复。

- 检查五个分类均无返回箭头，消息时间页左上角箭头返回先前分类或搜索结果。浅色和深色标题应清晰，点浮窗外关闭。
- 在私聊中覆盖双方历史消息、新消息、表情、分享卡片和语音，快速上下滚动、切换格式、切换时区，检查无重复时间、无错行，不覆盖撤回角标。关闭后重新进入聊天不再显示。
- 时间格式保存在 `time_style`，依次为时分、时分秒、月日时分、年月日时分、年月日时分秒及自定义格式（`time_custom_pattern`）；显示方式保存在 `time_scope`（仅原生时间条 / 精简气泡时间 / 每条完整显示）；是否隐藏原生居中时间条保存在 `time_hide_native`（仅非「仅原生时间条」模式生效）。原生居中时间条由 SOChatTimeTableViewCell 渲染，只覆盖展示文本，不修改原始模型数据。

## 日志验收

1. 新安装或只有旧版网络、文件日志偏好时，调试默认关闭。切换普通功能，确认系统日志无插件输出，soultweak.log 不新增内容。
2. 打开调试，切换普通开关，检查两处都有相同事件。检查网络事件只含方法名，无 URL、正文或消息标识。
3. 关闭调试，重复操作并重启。原日志文件保留，文件大小应不再增长。
4. 升级时保留已有 debug_log 的值。旧日志文件可能含敏感信息，分享前请先检查。

## 6.46.0 适配核查

针对 `SOUL 6.46.0`（Build `261211202200`，arm64 `Soul_New`）完成了 Objective-C/Swift 元数据与关键汇编静态核查：

- 现有 89 个核心 Hook 方法签名与所属类全部存在，消息时间/防撤回依赖的私有 ivar、阅后即焚预览/倒计时/视频播完焚毁路径均与 6.17.0 保持一致。
- 「放宽送礼限制」的奇遇铃补丁改为动态定位（以 `followUserAction` 为锚点，匹配 `showPopup` → `friendlyStatus` → `ldr w8, [sp, #0xc]` + `cbz w8` + `cbz w28` 并按 `imm19` 动态生成无条件跳转），6.17.0（`0x100dce15c`）与 6.46.0（`0x1009af20c`）均精确命中；若未来版本不匹配则安全跳过。
- `NewTabBarController` 在 6.46.0 使用自定义底栏视图（`customTabBarView` / `_customTabBar` / `_cusTab25`），底部「我」长按入口已同时绑定系统 `tabBar` 与自定义底栏视图。
- `_TtC12SoulChatList20SoulSystemNoticeCell` 的 `calculateLayout`（6.46.0 位于 `0x4284c20`）仍存在单行副标题高度无上限的问题，`Features/SystemNoticeLayoutFix.m` 继续生效。
- `AudioMatchChatViewController` 已在 6.46.0 中移除，「隐藏挚友邀请」在 6.46.0 上会安全跳过（6.17.0 保留兼容）。

## 构建与检查

在仓库根目录运行 python tweaks/soultweak/tests/check_settings.py 核对面板、文档和日志入口。构建仍使用 scripts/build_tweak.sh，额外编译文件在 tweak.env 的 EXTRA_SOURCES 中声明。
