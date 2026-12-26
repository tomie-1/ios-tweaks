# TFTool

TestFlight 批量「停止测试」。包名 `com.tomie.tftool`，注入 `com.apple.TestFlight`。

## 功能

- 在 TestFlight 右下角放一个圆形悬浮按钮（`checklist` 图标，有底部 tab bar 时浮在它上方），点开从底部弹出多选 sheet。按钮可拖动，本次运行期间保持位置；重开 App 会回到默认右下角。
- 点按选中；两指落下后直接上下拖动可按区间批量选中/取消，拖到列表边缘会自动滚动。单指用于滚动和点按。拖动期间会临时禁用 sheet 下拉手势，避免半高状态下弹动。
- 底部固定工具栏：全选/全不选、已选数量、停止测试；顶部保留刷新和取消。
- 「停止测试」调用 TestFlight 自己的退订接口；选中 5 个以上或全选时会二次确认。执行期间锁定选择和提交，结束后刷新列表。完成回调无法证明退订成功，无回调及超时项标为待确认。
- 每个 App 右侧标出是否已安装，以及装的是「测试版 / 正式版」。

## 说明

- 使用 TestFlight 内部对象 `OASAppList`、`OASAppContext`、`OASInviteManager`，不直接拼服务器请求。
- 列表使用 66pt 紧凑行、48pt 方形图标，名称与状态胶囊分层显示。
- 已在 TestFlight 3.5.2 上验证。
- 调试日志：App 沙盒 `Documents/tftool.log`。
