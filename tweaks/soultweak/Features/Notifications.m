#import "Notifications.h"
#import "../Core/Logger.h"
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

// —— H. 回前台清除已送达通知（系统级，无类依赖）——
void SoulInstallClearNotif(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *note) {
        if (!SoulDef(kFxClearNotif)) return;
        [[UNUserNotificationCenter currentNotificationCenter] removeAllDeliveredNotifications];
        SoulLog(@"clear-notif: delivered notifications cleared");
    }];
}
