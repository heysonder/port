// Shows a running game, and Port's Steam, in the Dock with the icon Port made for it. The engine would show the
// program's Windows icon, flat. PORT_ICONS names the folder: <app id>.png for a game, steam.png for Steam.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <crt_externs.h>
#include <dlfcn.h>

static NSString *file;
static id picture;
static IMP original;

// The engine sets the icon again now and then, from the program's windows. It gets this one each time.
static void setIcon(id app, SEL name, id given) { ((void (*)(id, SEL, id))original)(app, name, picture ?: given); }

static void takeOver(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    SEL set = sel_registerName("setApplicationIconImage:");
    Class application = objc_getClass("NSApplication"); Method method = class_getInstanceMethod(application, set);
    if (original || !method) return;
    picture = ((id (*)(id, SEL, id))objc_msgSend)([objc_getClass("NSImage") alloc], sel_registerName("initWithContentsOfFile:"), file);
    if (!picture) return;   // the engine's own icon will do
    original = method_setImplementation(method, (IMP)setIcon);
    id app = ((id (*)(id, SEL))objc_msgSend)((id)application, sel_registerName("sharedApplication"));
    ((void (*)(id, SEL, id))objc_msgSend)(app, set, picture);
}

void startIcon(const char *name)
{
    const char *folder = getenv("PORT_ICONS");
    if (!folder) return;
    file = [[NSString alloc] initWithFormat:@"%s/%s.png", folder, name];
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &file, takeOver,
                                    CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}

// Iridium 27 runs every program from one loader bundle, so the program can't be told apart by the file it runs from.
// The engine tells LaunchServices its name instead ("Steam (Port)", or a game's Steam folder), and that is only known
// once the program is up; so the icon is chosen each time the engine sets one. PORT_GAME_IDS maps folders to app ids.
NSString *pictureNameForDisplayName(void)
{
    CFTypeRef (*current)(void) = dlsym(RTLD_DEFAULT, "_LSGetCurrentApplicationASN");
    CFTypeRef (*copy)(int, CFTypeRef, CFStringRef) = dlsym(RTLD_DEFAULT, "_LSCopyApplicationInformationItem");
    CFStringRef *key = dlsym(RTLD_DEFAULT, "_kLSDisplayNameKey");
    CFTypeRef app = current ? current() : NULL;
    if (!app || !copy || !key || !*key) return nil;
    NSString *name = [(id)copy(-2, app, *key) autorelease];
    if (![name isKindOfClass:[NSString class]]) return nil;
    if ([name isEqualToString:@"Steam (Port)"]) return @"steam";
    const char *list = getenv("PORT_GAME_IDS");
    NSString *games = list ? [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:list] encoding:NSUTF8StringEncoding error:NULL] : nil;
    for (NSString *line in [games componentsSeparatedByString:@"\n"])
    {
        NSArray *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count == 2 && [parts[0] isEqualToString:name] && [parts[1] intValue] > 0) return [NSString stringWithFormat:@"%d", [parts[1] intValue]];
    }
    return nil;
}

// A program installed outside Steam (a game's own launcher) is found by its Windows path, the first argument on
// Iridium 27, as Port keys it (IconStore.programKey): FNV-1a, 64 bits, of the path in lower case.
NSString *programKey(void)
{
    static NSString *key; static BOOL looked;
    if (looked) return key;
    looked = YES;
    int argc = *_NSGetArgc(); char **argv = *_NSGetArgv();
    if (argc < 2 || !argv[1]) return nil;
    NSString *path = [[[NSString stringWithUTF8String:argv[1]] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\""]] lowercaseString];
    if (path.length < 4 || [path characterAtIndex:1] != ':') return nil;
    uint64_t hash = 0xcbf29ce484222325ULL;
    for (const unsigned char *c = (const unsigned char *)path.UTF8String; *c; c++) hash = (hash ^ *c) * 0x100000001b3ULL;
    key = [[NSString alloc] initWithFormat:@"%016llx", hash];
    if (getenv("PORT_COMPANION_DEBUG")) fprintf(stderr, "port program: %s %s\n", path.UTF8String, key.UTF8String);
    return key;
}

// The program's own name from Port's list (PORT_ICONS/programs.txt), or nil.
static NSString *programName(void)
{
    const char *icons = getenv("PORT_ICONS"); NSString *key = programKey();
    if (!icons || !key) return nil;
    NSString *list = [NSString stringWithContentsOfFile:[NSString stringWithFormat:@"%s/programs.txt", icons] encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [list componentsSeparatedByString:@"\n"])
    {
        NSArray *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count == 2 && [parts[0] isEqualToString:key] && [parts[1] length]) return parts[1];
    }
    return nil;
}

// The Dock labels a program that came into it while running after its process name, which for every program here is
// the loader's, "wine"; the name the engine tells LaunchServices doesn't reach it. CPSSetProcessName is the call Java
// and Python use for the same thing. The program's own name if Port knows it, otherwise the engine's.
void nameInDock(void)
{
    typedef OSStatus (*for_pid_t)(pid_t, void *);
    typedef OSStatus (*set_name_t)(void *, const char *);
    static for_pid_t forPID; static set_name_t setName;
    if (!setName) { forPID = dlsym(RTLD_DEFAULT, "GetProcessForPID"); setName = dlsym(RTLD_DEFAULT, "CPSSetProcessName"); }
    if (!forPID || !setName) return;
    @autoreleasepool {
        NSString *name = programName();
        if (!name)
        {
            CFTypeRef (*current)(void) = dlsym(RTLD_DEFAULT, "_LSGetCurrentApplicationASN");
            CFTypeRef (*copy)(int, CFTypeRef, CFStringRef) = dlsym(RTLD_DEFAULT, "_LSCopyApplicationInformationItem");
            CFStringRef *key = dlsym(RTLD_DEFAULT, "_kLSDisplayNameKey");
            CFTypeRef app = current ? current() : NULL;
            if (app && copy && key && *key) name = [(id)copy(-2, app, *key) autorelease];
        }
        if (![name isKindOfClass:[NSString class]] || !name.length) return;
        struct { uint32_t high, low; } psn;
        OSStatus found = forPID(getpid(), &psn), named = found ? found : setName(&psn, name.UTF8String);
        static NSString *told;
        if (![told isEqualToString:name]) { [told release]; told = [name copy]; fprintf(stderr, "port dock name: %s%s\n", name.UTF8String, named ? " (refused)" : ""); }
    }
}

static NSString *folder;
static NSMutableDictionary *pictures;   // by picture name; NSNull when there is none

static void setIconByName(id app, SEL name, id given)
{
    id chosen = nil;
    @autoreleasepool {
        NSString *wanted = pictureNameForDisplayName();
        if (!wanted && programKey()) wanted = [@"program-" stringByAppendingString:programKey()];   // see IconStore.refreshPrograms
        if (wanted)
        {
            chosen = pictures[wanted];
            if (!chosen)
            {
                NSString *path = [NSString stringWithFormat:@"%@/%@.png", folder, wanted];
                chosen = [[[objc_getClass("NSImage") alloc] initWithContentsOfFile:path] autorelease] ?: (id)[NSNull null];
                pictures[wanted] = chosen;
                fprintf(stderr, "port icon: %s%s\n", wanted.UTF8String, chosen == (id)[NSNull null] ? " (no picture)" : "");
            }
            if (chosen == (id)[NSNull null]) chosen = nil;
        }
    }
    ((void (*)(id, SEL, id))original)(app, name, chosen ?: given);
}

static void takeOverByName(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    SEL set = sel_registerName("setApplicationIconImage:");
    Class application = objc_getClass("NSApplication"); Method method = class_getInstanceMethod(application, set);
    if (original || !method) return;
    pictures = [NSMutableDictionary new];
    original = method_setImplementation(method, (IMP)setIconByName);
}

void startIconByName(void)
{
    const char *icons = getenv("PORT_ICONS");
    if (!icons) return;
    folder = [[NSString alloc] initWithUTF8String:icons];
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &folder, takeOverByName,
                                    CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
