#import "Logger.h"
#import <stdarg.h>

void SoulWriteLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    @synchronized (SoulLogMonitor()) {
        if (!SoulDef(kSoulDebugLog)) return;
        NSLog(@"[SoulTweak] %@", msg);
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
        FILE *f = fopen(SoulDataPath(@"soultweak.log").fileSystemRepresentation, "a");
        if (f) { fputs(line.UTF8String, f); fclose(f); }
    }
}
