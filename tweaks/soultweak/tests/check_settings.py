"""Static regression checks for settings and logging. Run with Python 3."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


menu = read("UI/Menu.m")
rows = re.findall(r'Option\(@"([^"]+)", (\w+), @"[^"]+", @"[^"]*"\)', menu)
assert all(key != "nil" for _, key in rows)
assert "兼容性检测" not in menu and "实验功能" not in menu
assert "STDiagnostics" not in read("UI/Tools.m")
assert "SoulRegistrationStatus" not in read("SoulTweak.x")
assert "NSDirectionalRectEdgeTop" in menu and "systemFontOfSize:10" in menu
assert re.findall(r'Group\(@"([^"]+)"', menu) == ["聊天", "状态", "分享", "广告", "其他"]
assert 'setImage:Orbit(' in menu
assert read("SoulTweak.x").count('@"handleRecallMessageWith:"') == 1
for removed in ("activeOnly", "已开启", "项开启", "UIBarButtonSystemItemDone",
                "UIModalPresentationPageSheet", "sheetPresentationController"):
    assert removed not in menu, removed
assert "UINavigationController" not in menu and "UIScreenEdgePanGestureRecognizer" not in menu
assert "self.heading.hidden = (menu != nil)" in menu
assert "self.heading.text = menu ? nil : page.title" in menu
assert "backButtonTitle" not in menu and 'systemImageNamed:@"chevron.backward"' in menu
assert "heading.heightAnchor constraintEqualToConstant:64" in menu
assert "back.widthAnchor constraintEqualToConstant:48" in menu and "self.pages[count - 2]" in menu
assert "self.back.hidden = self.pages.count == 1" in menu
assert menu.index("addSubview:backdrop") < menu.index("addSubview:card")
assert "backdrop addTarget:self action:@selector(closePanel)" in menu
assert "heading.textColor = UIColor.labelColor" in menu
assert "card.backgroundColor = PanelColor()" in menu and "keyboardLayoutGuide.topAnchor" in menu
assert "UIBlurEffect" not in menu and "UIVisualEffectView" not in menu
assert "colorWithWhite:0 alpha:0.52" in menu and "UIModalPresentationOverFullScreen" in menu
assert "safe.leadingAnchor constant:11" in menu and "safe.trailingAnchor constant:-11" in menu
assert "toggleSearch" in menu and "magnifyingglass" in menu and "tabs.layer.cornerRadius = 29" in menu
assert "self.tableView.tableHeaderView = self.search" not in menu
assert menu.count("[[STMenu alloc]") == 1
assert "self.detail = self.groups.firstObject;" in menu
assert "append(group.section, group)" not in menu and "Tile(" not in menu
assert "tabs.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor" in menu
assert "self.search.placeholder" in menu and 'menu.search.text = @"";' in menu
assert "UIStackViewDistributionFillEqually" in menu and "menu.detail = menu.groups[sender.tag]" in menu
assert "navView" not in menu and "UIPanGestureRecognizer" in menu
assert "UIView *host = vc.view;" in menu and "SoulRemoveEntry" in read("SoulTweak.x")
assert "SoulInstallTabLongPress" in menu and "customTabBarView" in menu and "NewTabBarController" in read("SoulTweak.x")
assert "kLoveBellInsnVaddr" not in read("SoulTweak.x")
assert "SoulResolveLoveBellPatch" in read("SoulTweak.x") and "_TtC3ACC19SOUserNewHomepageVC" in read("SoulTweak.x")
picker = read("UI/Settings.m")
assert "xmark" not in picker and "UIControl *background" not in picker
assert "@[cancel, sendBtn]" in picker
assert picker.count("@selector(cancelTapped:)") == picker.count("@selector(sendTapped:)") == 1
main = read("SoulTweak.x")
assert "current != l" in main
assert 'SoulValueForKey(SoulValueForKey(model, @"message"), @"msgId")' in main
assert main.count("SoulVoiceMessageID(") == 3
assert "object_getClass(msg) != gTimestampOwner" in main
assert "gOwnRecallHookedClasses" not in main
assert "@synchronized (SoulLogMonitor())" in read("Core/Config.m")
logger = read("Core/Logger.m")
assert logger.index("@synchronized (SoulLogMonitor())") < logger.index("!SoulDef(kSoulDebugLog)") < logger.index("NSLog(")
keys = dict(re.findall(r'const (kSoul\w+)\s*=\s*@"([^"]+)"', read("Core/Config.m")))
assert len(rows) == len({keys[key] for _, key in rows}) == 23
assert all(not keys[key].startswith("soulfx_") for _, key in rows)
assert "kFxAutoRead" not in menu and "kFxAutoRead" not in main and "SoulInstallAutoReadHooks" not in main
assert "SoulDef(item.key)" in menu
assert "SoulRemoveTime(cell);" in main and "originalTimeReuse(cell, cmd);" in main
time_code = read("Features/MessageTime.m")
assert "setTimestamp:" not in time_code and "setValue:" not in time_code
for reference in ("fromMine", "_readImage", "_messageStatusImage", "_pcNewUIPostView",
                  "_laPostView", "_customCartoonImage", "_messagelabel", "BoundsInCell(badge, cell)"):
    assert reference in time_code, reference
assert "SOPrivateShareUserCardCell" in main and "UpdateProfileTime" in main
assert "SoulRemoveRecallBadge(cell);" in main and "SoulRenderRecallBadge(" in main
assert "SoulHookRecallCellLayout" not in main
badge_code = read("Features/RecallBadge.m")
assert "STRecallBadgeFrame(" in badge_code and "SoulCellAvatarView(" in badge_code and '@"已撤回"' in badge_code
assert "STCardTimeFrame(" in time_code and '"_bottomView"' in time_code
assert "STTimeFrame(" in time_code and "CGRect slots[]" not in time_code
assert "HH:mm:ss" in time_code and "yyyy-MM-dd HH:mm" in time_code and "yyyy-MM-dd HH:mm:ss" in time_code
assert "SOChatTimeTableViewCell" in main and "ProcessTimeBarLayouts" in main and "TimeBarAwareCellHeight" in main
assert "ReloadMsgLayoutNoFlash" in main and "SmoothReloadUINoFlash" in main and "ForceReloadUINoFlash" in main
assert "SoulInstallChatReloadFixHooks" in main and 'SoulSkipGroup(@"chatreloadfix")' in main and "return 0.01;" in main
assert "NSMutableOrderedSet" in main and "removeObjectsInRange:" in main
assert 'SoulSkipGroup(@"blockinput")' in main
assert "performWithoutAnimation" in time_code and "performWithoutAnimation" in badge_code
assert "setDisableActions:YES" in time_code and "setDisableActions:YES" in badge_code
assert "[cv layoutIfNeeded];" in main and "[tc.contentView layoutIfNeeded];" in main
assert '"_messagesendingImage"' not in time_code and "iv.image" in time_code
assert "SoulHideNativeTimeBar" in read("UI/Tools.m")
assert "SoulInstallSnapUnlockHooks" in main and "NSURLSession" not in main
assert "SoulInstallSystemNoticeLayoutFixHooks" in main
assert "SoulInstallAdHooks" in main and "SoulInstallPurifyHooks" in main
assert "SoulInstallScreenshotAuditHooks" in main
ad_code = read("Features/AdPurify.m")
assert "kHiddenByTweakKey" in ad_code and "view.hidden = NO;" in ad_code
assert "SoulAdChatBannerAdView" in ad_code and "SoulAdAcceleratePopupView" in ad_code
assert "SOMainSquareFloatingBall" in ad_code and "msgTypeAllowsAskTunTun:" in ad_code
assert "SOGlobalPopupViewManager" in ad_code and "SOFurionHandler25" in ad_code
assert "SoulPlanetConfig" in ad_code and "SoulPlanetCardModel" in ad_code and "FilterPlanetCoreCards" in ad_code
assert "SoulPlanetSixCardConfigModel" in ad_code and "slotIndexForCard:fallbackIndex:" in ad_code
assert "SoulPlanetCardConfig" in ad_code and "FilterPlanetSubCards" in ad_code
assert "kSoulPurifyCardExplore" in ad_code
audit_code = read("Features/ScreenshotAudit.m")
assert "SOPCScreenshotAuditManager" in audit_code and "handleScreenshot" in audit_code
notif_code = read("Features/Notifications.m")
assert "UIApplicationWillEnterForegroundNotification" in notif_code and "UIApplicationDidEnterBackgroundNotification" in notif_code
cfg_code = read("Core/Config.m")
assert "SoulExportConfigJSON" in cfg_code and "SoulImportConfigJSON" in cfg_code and "SoulValidateTimePattern" in cfg_code
tools_code = read("UI/Tools.m")
assert "STBackupOptions" in tools_code and "STPurifyOptions" in tools_code and "promptCustomTimePattern" in tools_code
sysnotice_code = read("Features/SystemNoticeLayoutFix.m")
assert "_TtC12SoulChatList20SoulSystemNoticeCell" in sysnotice_code and "SoulSingleLineHeightCap" in sysnotice_code
snap_code = read("Features/SnapUnlock.m")
assert "SOSnapshotCountdownView" in snap_code and "videoPlayerCurrentDidPlayCompleted:" in snap_code
assert "UISaveVideoAtPathToSavedPhotosAlbum" in snap_code and "UIImageWriteToSavedPhotosAlbum" in snap_code
assert "SoulDef(kSoulOwnRecall)" in read("SoulTweak.x")
assert [row for row in rows if "日志" in row[0] or "log" in keys[row[1]]] == [
    ("调试日志", "kSoulDebugLog")
]
review = read("ANDROID_REVIEW.md")
for title, key in rows:
    assert review.count(f"\n|{title}|") == 1, title
    value = "关"
    assert f"|{title}|{keys[key]}|{value}|" in read("FEATURES.md"), title

assert "if (SoulDef(kSoulDebugLog)) SoulWriteLog" in read("Core/Logger.h")
assert not re.search(r'@"[^"]+"\s*:\s*kSoulDebugLog', read("Core/Config.m").split("SoulLegacyKeyMap")[0])
for file in ROOT.rglob("*.[mx]"):
    source = file.read_text(encoding="utf-8")
    assert file.relative_to(ROOT).as_posix() in read("tweak.env"), file
    if file != ROOT / "Core/Logger.m":
        assert not re.search(r'\b(NSLog|os_log|SoulWriteLog)\s*\(|@"soultweak\.log"|@"soulfx\.log"', source), file
    for call in re.findall(r"SoulLog\((.*?)\);", source, re.S):
        assert not re.search(r"absoluteString|HTTPBody|msgId|\bmid\b|url=|body=|RESP ", call), call
print("OK: 23 settings, documented defaults, clean keys, single opt-in logger")
