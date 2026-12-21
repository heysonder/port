// Gives a running game the same identity as its entry in the Games app.
//
// Games lists as played whatever app was in front, by bundle identifier. A game runs in Wine's loader, which has none,
// so macOS notes it under the loader's path and Games never connects the two.
// PORT_GAME_IDS names a file with a line for each game: its Steam folder, a tab, its app id.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <CoreGraphics/CGGeometry.h>
#include <math.h>
#include <crt_externs.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>

static NSString *identifier;
void startRecorder(int game);
void startIcon(const char *name);
void startIconByName(void);
NSString *pictureNameForDisplayName(void);
NSString *programKey(void);
NSString *programName(void);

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

// Iridium 27 runs every program from one loader bundle (wine.app), whose identifier is the engine's. macOS takes an
// app's identifier when it checks in with LaunchServices and won't take another for a bundle afterwards, so the game
// is recognised before that, from its command line: Steam starts it by its path, "C:\...\steamapps\common\<folder>\...".
// The bundle's identifier is the game's only until AppKit has checked in, and the engine's again from then on: Metal
// names its folder of finished shaders after it, and a new name would have every shader built again.
static NSString *gameFromCommandLine(void)
{
    const char *list = getenv("PORT_GAME_IDS"); int argc = *_NSGetArgc(); char **argv = *_NSGetArgv();
    if (!list || argc < 2) return nil;
    NSString *command = [NSString stringWithUTF8String:argv[1]];
    NSRange common = [command rangeOfString:@"\\steamapps\\common\\" options:NSCaseInsensitiveSearch];
    if (!command || common.location == NSNotFound) return nil;
    NSString *rest = [command substringFromIndex:NSMaxRange(common)];
    NSRange slash = [rest rangeOfString:@"\\"];
    if (slash.location == NSNotFound || slash.location == 0) return nil;
    NSString *name = [rest substringToIndex:slash.location];
    NSString *games = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:list] encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [games componentsSeparatedByString:@"\n"])
    {
        NSArray *parts = [line componentsSeparatedByString:@"\t"];
        if (parts.count == 2 && [parts[0] caseInsensitiveCompare:name] == NSOrderedSame && [parts[1] intValue] > 0)
            return [[NSString alloc] initWithFormat:@"sh.cmf.port.game.%d", [parts[1] intValue]];
    }
    return nil;
}

static CFStringRef engineIdentifier;

static void setBundleIdentifier(CFStringRef value)
{
    CFDictionaryRef info = CFBundleGetInfoDictionary(CFBundleGetMainBundle());
    if (info && value) CFDictionarySetValue((CFMutableDictionaryRef)info, kCFBundleIdentifierKey, value);
}

// The program's own name, or the game's folder, goes into the bundle's information before AppKit checks in, so the
// window list (Mission Control, screen sharing) says "Grand Theft Auto V Enhanced", not "Iridium 27". The Dock's label
// is the bundle's folder: the engine runs such a program from a copy of wine.app named after it (port_choose_loader).
static void setBundleName(NSString *name)
{
    CFMutableDictionaryRef info = (CFMutableDictionaryRef)CFBundleGetInfoDictionary(CFBundleGetMainBundle());
    if (!info || !name.length) return;
    CFDictionarySetValue(info, kCFBundleNameKey, (CFStringRef)name);
    CFDictionarySetValue(info, CFSTR("CFBundleDisplayName"), (CFStringRef)name);
    CFDictionaryRef local = CFBundleGetLocalInfoDictionary(CFBundleGetMainBundle());
    if (local) { CFDictionaryRemoveValue((CFMutableDictionaryRef)local, kCFBundleNameKey); CFDictionaryRemoveValue((CFMutableDictionaryRef)local, CFSTR("CFBundleDisplayName")); }
}

static NSString *gameFolder(void)
{
    int argc = *_NSGetArgc(); char **argv = *_NSGetArgv();
    if (argc < 2) return nil;
    NSString *command = [NSString stringWithUTF8String:argv[1]];
    NSRange common = [command rangeOfString:@"\\steamapps\\common\\" options:NSCaseInsensitiveSearch];
    if (!command || common.location == NSNotFound) return nil;
    NSString *rest = [command substringFromIndex:NSMaxRange(common)];
    NSRange slash = [rest rangeOfString:@"\\"];
    return slash.location == NSNotFound || slash.location == 0 ? nil : [rest substringToIndex:slash.location];
}

static void checkedIn(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    setBundleIdentifier(engineIdentifier);
}

// Should the command line not say (a game started by a relative path), the engine's name for the program still
// starts the freeze recorder and the play tally once the program comes into the Dock; Games then won't count it.
static IMP setPolicy;

static BOOL setPolicyByName(id app, SEL name, long policy)
{
    static BOOL looked;
    if (policy == 0 && !looked && !identifier)   // 0: regular, in the Dock
    {
        looked = YES;
        @autoreleasepool {
            NSString *game = pictureNameForDisplayName();   // an app id, "steam", or nil
            if (game.intValue > 0) startRecorder(game.intValue);
        }
    }
    return ((BOOL (*)(id, SEL, long))setPolicy)(app, name, policy);
}

static void watchPolicy(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    Method method = class_getInstanceMethod(objc_getClass("NSApplication"), sel_registerName("setActivationPolicy:"));
    if (method && !setPolicy) setPolicy = method_setImplementation(method, (IMP)setPolicyByName);
}

// A helper a game installed beside itself (Rockstar's launcher once the game is up, its sign-in helper) keeps running
// with no window of its own: on Windows it waits in the tray. Here it took a Dock tile a click did nothing with. Such a
// program, one Port named (programs.txt) that isn't a game from Steam's library, is in the Dock only while one of its
// windows is on screen: a second without one takes it out, a window back puts it back.
static BOOL showsAWindow(id app)
{
    id windows = ((id (*)(id, SEL))objc_msgSend)(app, sel_registerName("windows"));
    id screens = ((id (*)(id, SEL))objc_msgSend)(objc_getClass("NSScreen"), sel_registerName("screens"));
    for (id window in windows)
    {
        if (!((BOOL (*)(id, SEL))objc_msgSend)(window, sel_registerName("isVisible"))) continue;
        if (((BOOL (*)(id, SEL))objc_msgSend)(window, sel_registerName("isMiniaturized"))) return YES;   // in the Dock already, and a click brings it back
        if (((double (*)(id, SEL))objc_msgSend)(window, sel_registerName("alphaValue")) < 0.05) continue;
        CGRect frame = ((CGRect (*)(id, SEL))objc_msgSend)(window, sel_registerName("frame"));
        if (frame.size.width < 120 || frame.size.height < 80) continue;   // a tooltip or a tray menu's leftovers
        for (id screen in screens)
        {
            CGRect area = ((CGRect (*)(id, SEL))objc_msgSend)(screen, sel_registerName("frame"));
            double across = fmin(frame.origin.x + frame.size.width, area.origin.x + area.size.width) - fmax(frame.origin.x, area.origin.x);
            double down = fmin(frame.origin.y + frame.size.height, area.origin.y + area.size.height) - fmax(frame.origin.y, area.origin.y);
            if (across >= 60 && down >= 60) return YES;   // the browser's are far off screen
        }
    }
    return NO;
}

static char without_observer;
static void dockWhileShown(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    static int without;
    id app = ((id (*)(id, SEL))objc_msgSend)(objc_getClass("NSApplication"), sel_registerName("sharedApplication"));
    if (!app) return;
    [[NSRunLoop mainRunLoop] addTimer:[NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        long policy = ((long (*)(id, SEL))objc_msgSend)(app, sel_registerName("activationPolicy"));
        if (policy == 2) return;   // prohibited: the engine keeps it out already
        BOOL shown = showsAWindow(app);
        without = shown ? 0 : without + 1;
        if (shown && policy == 1) ((BOOL (*)(id, SEL, long))objc_msgSend)(app, sel_registerName("setActivationPolicy:"), 0);
        else if (without >= 2 && policy == 0) ((BOOL (*)(id, SEL, long))objc_msgSend)(app, sel_registerName("setActivationPolicy:"), 1);
    }] forMode:NSRunLoopCommonModes];
}

// Steam's own helper is named in that list too, for the Dock's label. The engine already keeps it in the Dock only while
// it has a window to show (port_watchWindows), and two of them deciding would undo each other.
static BOOL isSteamHelper(void)
{
    const char *path = *_NSGetArgc() > 1 ? (*_NSGetArgv())[1] : NULL;
    return path && strcasestr(path, "\\steamwebhelper.exe") != NULL;
}

static void startIridium27(void)
{
    @autoreleasepool { programKey(); setBundleName(gameFolder() ?: programName()); }   // now, from the command line as it came: the engine rewrites it later
    startIconByName();
    BOOL helper = NO;
    @autoreleasepool { helper = !gameFolder() && programName() != nil && !isSteamHelper(); }
    if (helper) CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &without_observer, dockWhileShown,
                                                CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    if (!getenv("PORT_GAME_IDS")) return;
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &setPolicy, watchPolicy,
                                    CFSTR("NSApplicationWillFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    @autoreleasepool { identifier = gameFromCommandLine(); }
    if (!identifier) return;
    engineIdentifier = CFBundleGetIdentifier(CFBundleGetMainBundle());
    if (engineIdentifier) CFRetain(engineIdentifier);
    setBundleIdentifier((CFStringRef)identifier);
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &engineIdentifier, checkedIn,
                                    CFSTR("NSApplicationWillFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}

__attribute__((constructor)) static void start(void)
{
    char path[4096] = ""; uint32_t size = sizeof(path);
    @autoreleasepool { identifier = findIdentifier(); }
    if (!_NSGetExecutablePath(path, &size) && strstr(path, "/port-dock-names/Steam (Port)")) startIcon("steam");
    // wine.app, or a copy of it named after the program (the engine's port_choose_loader), beside the engine's libraries.
    size_t length = strlen(path);
    BOOL iridium27 = strstr(path, "/aarch64-unix/") && length > 24 && !strcmp(path + length - 24, ".app/Contents/MacOS/wine");
    if (iridium27) startIridium27();   // its icon is chosen by the program's name there
    if (!identifier) return;
    if (!iridium27) startIcon(strrchr(identifier.UTF8String, '.') + 1);
    startRecorder(atoi(strrchr(identifier.UTF8String, '.') + 1));
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &identifier, tellLaunchServices,
                                    CFSTR("NSApplicationDidFinishLaunchingNotification"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
