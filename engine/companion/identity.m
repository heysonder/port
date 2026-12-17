// Gives a running game the same identity as its entry in the Games app.
//
// Games lists as played whatever app was in front, by bundle identifier. A game runs in Wine's loader, which has none,
// so macOS notes it under the loader's path and Games never connects the two.
// PORT_GAME_IDS names a file with a line for each game: its Steam folder, a tab, its app id.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>

static NSString *identifier;
void startRecorder(int game);
void startIcon(const char *name);

/// The identifier for this program, or nil when it isn't a game. The engine runs each game under the name of its folder.
static NSString *findIdentifier(void)
{
    const char *list = getenv("PORT_GAME_IDS"); char path[4096]; uint32_t size = sizeof(path);
    if (!list || _NSGetExecutablePath(path, &size) || !strstr(path, "/port-dock-names/")) return nil;
    NSString *name = [[NSString stringWithUTF8String:path] lastPathComponent];
    NSString *games = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:list] encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [games componentsSeparatedByString:@"\n"])
    {
        NSArray *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count == 2 && [parts[0] isEqualToString:name] && [parts[1] intValue] > 0)
            return [[NSString alloc] initWithFormat:@"sh.cmf.port.game.%d", [parts[1] intValue]];
    }
    return nil;
}

// Only LaunchServices is told. The identifier the program itself sees stays as it was, because Metal names its folder
// of finished shaders after that, and a new name would have every shader built again.
static void tellLaunchServices(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    CFTypeRef (*current)(void) = dlsym(RTLD_DEFAULT, "_LSGetCurrentApplicationASN");
    OSStatus (*set)(int, CFTypeRef, CFStringRef, CFTypeRef, CFDictionaryRef *) = dlsym(RTLD_DEFAULT, "_LSSetApplicationInformationItem");
    CFTypeRef app = current ? current() : NULL;
    OSStatus result = app && set ? set(-2, app, kCFBundleIdentifierKey, (CFStringRef)identifier, NULL) : -1;
    fprintf(stderr, "port identity: %s%s\n", identifier.UTF8String, result ? " was refused" : "");
}

__attribute__((constructor)) static void start(void)
{
    char path[4096]; uint32_t size = sizeof(path);
    @autoreleasepool { identifier = findIdentifier(); }
    if (!_NSGetExecutablePath(path, &size) && strstr(path, "/port-dock-names/Steam (Port)")) startIcon("steam");
    if (!identifier) return;
    startIcon(strrchr(identifier.UTF8String, '.') + 1);
    startRecorder(atoi(strrchr(identifier.UTF8String, '.') + 1));
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &identifier, tellLaunchServices,
                                    CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
