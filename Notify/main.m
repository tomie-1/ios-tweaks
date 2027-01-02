#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <unistd.h>

@interface BBSectionInfo : NSObject
@property BOOL allowsNotifications;
@property(readonly) BOOL isModificationAllowed, suppressFromSettings;
@property(readonly) NSString *sectionID, *displayName, *appName;
@property(readonly) NSInteger authorizationStatus;
@end
@interface BBSettingsGateway : NSObject
- (NSDictionary *)allSectionInfo;
- (BBSectionInfo *)sectionInfoForSectionID:(NSString *)key;
- (void)setSectionInfo:(BBSectionInfo *)info forSectionID:(NSString *)key;
@end

static BBSettingsGateway *gateway(void) {
    dlopen("/System/Library/PrivateFrameworks/BulletinBoard.framework/BulletinBoard", RTLD_NOW);
    return [NSClassFromString(@"BBSettingsGateway") new];
}
static int check(void) {
    BBSettingsGateway *g=gateway();
    NSDictionary *d=[g allSectionInfo];
    printf("records=%lu class=%s\n",(unsigned long)d.count,object_getClassName(d));
    if (![d isKindOfClass:NSDictionary.class] || !d.count) return 1;
    NSCountedSet *stats=[NSCountedSet new];
    for (BBSectionInfo *i in d.allValues) {
        [stats addObject:[NSString stringWithFormat:@"allow=%d editable=%d hidden=%d auth=%ld",i.allowsNotifications,i.isModificationAllowed,i.suppressFromSettings,(long)i.authorizationStatus]];
    }
    for (NSString *s in stats) printf("%s count=%lu\n",s.UTF8String,(unsigned long)[stats countForObject:s]);
    return 0;
}
int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc==2 && !strcmp(argv[1],"--check")) return check();
        return UIApplicationMain(argc,argv,nil,@"NotifyDelegate");
    }
}
