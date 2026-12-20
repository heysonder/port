// Shows a running game, and Port's Steam, in the Dock with the icon Port made for it. The engine would show the
// program's Windows icon, flat. PORT_ICONS names the folder: <app id>.png for a game, steam.png for Steam.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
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

static NSString *folder;
static NSMutableDictionary *pictures;   // by picture name; NSNull when there is none

static void setIconByName(id app, SEL name, id given)
{
    id chosen = nil;
    @autoreleasepool {
        NSString *wanted = pictureNameForDisplayName();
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
