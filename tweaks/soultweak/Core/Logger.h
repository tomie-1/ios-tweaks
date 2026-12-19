#import "Config.h"

void SoulWriteLog(NSString *format, ...) NS_FORMAT_FUNCTION(1,2);
// 关闭时不求值日志参数。
#define SoulLog(...) do { if (SoulDef(kSoulDebugLog)) SoulWriteLog(__VA_ARGS__); } while (0)
