# SoulTweak

SOUL 6.17 助手。包名 `com.tomie.soultweak`，注入 `Soul_New`。

## 入口

打开 SOUL 设置网页，点右上角蓝紫渐变星环按钮进入面板。入口依赖设置页 URL 匹配。

[完整功能清单和验证说明](FEATURES.md) · [Android 对照与开发计划](ANDROID_REVIEW.md)

## 菜单

首页支持搜索，点击「已开启」可集中查看或关闭已打开的功能。各分组进入二级页后可直接切换设置。点击完成或向下滑动关闭。

- 聊天互动、已读与状态、相册与分享、界面与声音、实验功能、诊断共六组，沿用原有 21 个配置键。
- 自动已读和禁止回执分别控制，开屏广告和应用内广告分别控制。
- 诊断页只保留一个调试日志开关，默认关闭，同时控制系统和文件输出。

## 配置

新安装的功能默认关闭，保留已有的显式偏好。旧版本没有保存超时撤回偏好时，升级后该功能会关闭。

统一放在 App 沙盒 `Library/Preferences/SoulFX/`：

- `config.plist`：功能开关（含 `soulfx_no_teen_popup`、`soulfx_no_ads`、`soulfx_auto_voice_text`）
- `soulfx.log`：调试日志（关闭后停止追加，保留旧文件）
- `recall.plist`：防撤回角标记录
- `skip.txt`：调试跳过分组（新增 `teen`、`autovoice`、`ads`）

## 已知限制

- 青少年弹窗通过拦截 `SOMainSquareViewController` 的展示入口和 `SOPrivateChatViewController` 的青少年提示实现；服务端强推或其它页面入口若未覆盖，可打开调试日志按 `teen:` 前缀排查后补充。
- 系统启动图在进程起来前由 iOS 绘制（`Assets.car` 的 `launch_launchImage`），dylib 无法修改或跳过。
- 语音转文字复用 `SOChatAudioMessageTableViewCell` 自带的转写按钮，群聊语音 cell 没有该按钮，暂不自动转写。
- 去广告拦截的是信息流/推荐/评论/搜索/群聊的广告开关和横幅视图；开屏广告仍由原有「跳过开屏广告」单独控制。
