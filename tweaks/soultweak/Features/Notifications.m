#import "Notifications.h"
#import "../Core/Logger.h"
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

// —— H. 回前台清除已送达通知（区分真正后台返回与系统弹窗/控制中心关闭）——
static BOOL gDidEnterBackground = NO;
static BOOL gClearedOnLaunch = NO;

static void SoulClearDeliveredNotifications(NSString *reason) {
    if (!SoulDef(kSoulClearNotif)) return;
    [[UNUserNotificationCenter currentNotificationCenter] removeAllDeliveredNotifications];
    SoulLog(@"clear-notif: delivered notifications cleared (%@)", reason);
}

void SoulInstallClearNotif(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:UIApplicationDidEnterBackgroundNotification
                    object:nil queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
        gDidEnterBackground = YES;
    }];
    [nc addObserverForName:UIApplicationWillEnterForegroundNotification
                    object:nil queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
        gDidEnterBackground = NO;
        SoulClearDeliveredNotifications(@"foreground");
    }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
        if (!gClearedOnLaunch) {
            gClearedOnLaunch = YES;
            SoulClearDeliveredNotifications(@"launch");
        } else if (gDidEnterBackground) {
            gDidEnterBackground = NO;
            SoulClearDeliveredNotifications(@"resume");
        }
    }];
}
