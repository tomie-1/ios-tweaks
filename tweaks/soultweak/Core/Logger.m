#import "Logger.h"
#import <stdarg.h>

void SoulWriteLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    @synchronized (SoulLogMonitor()) {
        if (!SoulDef(kFxDebugLog)) return;
        NSLog(@"[SoulDice] %@", msg);
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], msg];
        FILE *f = fopen(SoulFXPath(@"soulfx.log").fileSystemRepresentation, "a");
        if (f) { fputs(line.UTF8String, f); fclose(f); }
    }
}
