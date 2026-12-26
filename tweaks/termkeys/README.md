# TermKeys

给 iGhostVT 补上 Shift、Ctrl、`NL`、`Home`、`End`、方向键和 F1–F12。系统键盘没有这些键，键盘扩展也传不了真正的修饰键状态，所以插件把按键交给终端自己的按键入口（拿不到时退回 xterm 序列）。

只对 `wiki.qaq.iGhostVT` 生效：`TermKeysTweak.plist` 的过滤器和代码入口都限定同一个 bundle，注入到别的 App 里会直接跳过，既不挂 hook 也不画键栏。

## 布局

新增两行与原生键栏共用终端的 `inputAccessoryView`，由系统统一计算键盘高度。

- 上面一行只放 `F1`–`F12`，可横向滑动。
- 下面一行在窄屏放不下时可横滑：`Shift`、`Ctrl`、`NL`、`Home`、`End`，最右侧是方向键（按住连发）。
- 两行常驻，键栏高度固定。

在 iOS 15 上需检查键盘展开、收起和旋转后，终端首行、输入框和底部状态行均可见。

## iGhostVT

App 自带的附件栏一个按键都不改，只在它上面挂一层修饰键拦截器：Shift／Ctrl 亮着时点原生 Tab／Esc／方向键，改由插件发带对应修饰键的原生按键。

这不是可有可无的补丁——libghostty 的粘滞修饰键只有 Ctrl／Alt／Cmd，它的 `Modifier` 枚举里根本没有 Shift，自带栏的按键读的是它自己的状态机。不拦截的话，Shift 亮着按 Tab 只会发出普通 Tab，而 Shift 也不会熄灭；插件的 Ctrl 同理。

拦截器只在「Shift 或 Ctrl 亮着 + 落点是这几个键 + 手指没移动」时才接管，其余情况一律放行，横向滑动不受影响。

- `Shift`、`Ctrl`：单击一次生效，0.3 秒内再点一次锁定（右上角白点），再点解除。两个修饰键独立，可以同时生效，发送按键时按位叠加（例如 Shift+Ctrl+方向键）。键面用文字而不是 `⇧`/`^` 图标——iOS 的 shift 符号和 Caps Lock 几乎一样，容易被读成「大写锁定」。三态配色：灰底深字（熄灭）→ 浅蓝底蓝字（生效一次）→ 实心蓝底白字加白点（锁定）。
- `Ctrl` 亮着时，系统键盘输入的单个 ASCII 字符也会走 Ghostty 原生按键入口，例如 Ctrl 后按 `c` 发送 Ctrl+C、按 `d` 发送 Ctrl+D；Ctrl 锁定后持续生效。
- 点亮插件的 `Shift` 再按软件键盘回车，会发送原生 Shift+Enter。终端程序能否区分它与普通回车取决于键盘协议。原生发送失败时不补发普通回车。
- `NL`：发送 Ctrl+J 插入换行，用于 Codex / Claude Code 这类终端 Agent。
- `Home`、`End`：发送终端导航键，支持 Shift 和 Ctrl 组合。行首、行尾等具体行为由当前终端程序决定。
- F1–F12：走 Ghostty 原生 `sendKey`，不会被拆成单独的 ESC。

## 安装

- 越狱：deb 的过滤器只包含 iGhostVT，其他 App 不会被注入。
- TrollFools：把 `TermKeys.dylib` 注入 iGhostVT。

## 诊断日志

默认关闭。排查问题时可临时打开：

```
defaults write wiki.qaq.iGhostVT TermKeys.diag -bool YES
```

日志写在 App 容器的 `Documents/termkeys-diag.log`，累计到 256KB 会自动清空。排查完记得关掉并删除该文件。

## 限制

iOS 键盘扩展只能向输入框插入文本，不能把真正的硬件修饰键状态交给宿主 App。本插件因此把 Shift／Ctrl 和 F 键编码成终端序列；它只服务 iGhostVT 这类 xterm 兼容终端，不能让普通 App 获得 PC 那样的 F 键语义。
