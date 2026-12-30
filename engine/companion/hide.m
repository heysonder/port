// Keeps a program's windows out of sight, for what Port runs by itself while it sets things up.
//
// With PORT_HIDE_WINDOWS set, every window is see-through from the moment it exists, lets clicks past, and its program
// neither comes to the front nor shows in the Dock. The program can't tell: Steam's updater stops without a window.
// Hiding the app from outside is too late, and macOS doesn't always do it for one that isn't in the Dock.
//
// With PORT_STEAM_BACK_FILE set, Steam and its browser helper keep their windows out of sight while that file is there:
// Port writes it while it starts a game with Steam kept in the background (see "Steam staying back" below).
#import <Foundation/Foundation.h>
#include <CoreGraphics/CGGeometry.h>
#include <crt_externs.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static void (*setAlpha)(id, SEL, double), (*setIgnoresMouse)(id, SEL, BOOL), (*setSpaces)(id, SEL, unsigned long);
static id (*create)(id, SEL, CGRect, unsigned long, unsigned long, BOOL);
static BOOL (*setPolicy)(id, SEL, long);

static void alwaysClear(id window, SEL name, double alpha) { setAlpha(window, name, 0); }
static void alwaysIgnores(id window, SEL name, BOOL ignores) { setIgnoresMouse(window, name, YES); }
static void staysBehind(id app, SEL name, BOOL ignoring) {}
static BOOL staysOutOfDock(id app, SEL name, long policy) { return setPolicy(app, name, policy == 0 ? 1 : policy); }
static id createHidden(id window, SEL name, CGRect frame, unsigned long style, unsigned long backing, BOOL defer)
{
    window = create(window, name, frame, style, backing, defer);
    if (window) { setAlpha(window, sel_registerName("setAlphaValue:"), 0); setIgnoresMouse(window, sel_registerName("setIgnoresMouseEvents:"), YES); }
    return window;
}

// Steam's updater, whose window says no more than "Updating Steam", has no need to be seen on any start. It is the only
// window of steam.exe itself with just that title: Steam's real ones belong to its helper, and its errors say so.
static void (*setTitle)(id, SEL, NSString *);
// The program is the first argument that names an .exe. Steam's helper, which owns Steam's real windows (the main one
// is titled "Steam" too), is told where steam.exe is in a later argument, so looking for the name anywhere takes the
// helper for Steam and leaves its main window see-through.
static BOOL isProgram(const char *program)
{
    for (int i = 1; i < *_NSGetArgc(); i++)
    {
        const char *argument = (*_NSGetArgv())[i];
        size_t length = strlen(argument);
        if (argument[0] == '-' || length < 4 || strcasecmp(argument + length - 4, ".exe")) continue;
        const char *name = argument + length;
        while (name > argument && name[-1] != '/' && name[-1] != '\\') name--;
        return !strcasecmp(name, program);
    }
    return NO;
}
static BOOL isSteam(void) { return isProgram("steam.exe"); }
// Looked at as the program starts: by the time AppKit is up, Wine has written over the arguments.
static BOOL steam;
// The helper that owns Steam's windows; the ones it starts itself, which draw and fetch, are told their --type.
static BOOL isSteamWindows(void)
{
    if (!isProgram("steamwebhelper.exe")) return NO;
    for (int i = 1; i < *_NSGetArgc(); i++)
        if (!strncmp((*_NSGetArgv())[i], "--type=", 7)) return NO;
    return YES;
}
static BOOL isUpdater(id window) { return objc_getAssociatedObject(window, &setTitle) != nil; }
static void noticeUpdater(id window, SEL name, NSString *title)
{
    BOOL was = isUpdater(window), is = [title isEqualToString:@"Steam"];
    setTitle(window, name, title);
    if (was == is) return;
    objc_setAssociatedObject(window, &setTitle, is ? @YES : nil, OBJC_ASSOCIATION_RETAIN);
    ((void (*)(id, SEL, double))objc_msgSend)(window, sel_registerName("setAlphaValue:"), is ? 0 : 1);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(window, sel_registerName("setIgnoresMouseEvents:"), is);
}

// Steam staying back. Iridium 27 can't start Steam with -silent (`EngineKind.startsSteamSilently`), so Steam opens its
// main window when it starts, and its small box that says a game is launching every time it is asked to start one.
// Hiding Steam from outside comes too late, and Wine undoes it: ordering a window in unhides the program and makes
// it active. So while Port's file is there, every window Steam orders in is see-through and lets clicks past, the
// program neither unhides, nor comes to the front, nor goes in the Dock, and it hides itself. Once the file is gone,
// or Port asks for Steam's windows back (PortShowSteam), the windows are as Steam wants them again, and Steam stays
// hidden until someone opens it. Steam is often running already when Play is pressed, so its environment can't say
// when: the file is looked at each time, which costs a stat and a short read. While Steam is only there for games,
// Port keeps the file there and renews what it says, so Steam's windows stay out of sight however long Steam takes to
// make them.
static const char *backFile;
static ino_t backReleased;   // the file there was when Steam's windows were asked back; Port renews only its date
static BOOL anyKeptBack;
static char wantedAlpha, wantedIgnores, wantedSpaces;
static void (*orderWindow)(id, SEL, long, long), (*orderFront)(id, SEL, id), (*addChild)(id, SEL, id, long);
static void (*unhide)(id, SEL, id), (*activateIgnoring)(id, SEL, BOOL), (*activateNow)(id, SEL), (*tryToActivate)(id, SEL, BOOL);
static BOOL (*reopen)(id, SEL, id, BOOL);

// A file not renewed for two minutes was left by a Port that didn't get to take it away. The minutes are ones the Mac
// was awake for: the file says how long it had been awake when Port last renewed it (`Steam.holdWindowsBack`), on a
// clock that stands still in sleep and is the same in every program. By the file's date, a Mac that had slept looked
// left by Port as it woke, before Port could renew anything, and a Steam with a window to show came forward.
// A file that says more than the Mac has been awake is from before it last started. One that says nothing goes by
// its date.
static BOOL staysBack(void)
{
    struct stat info;
    char said[24] = "";
    if (!backFile || stat(backFile, &info)) return NO;
    long long age = time(NULL) - info.st_mtimespec.tv_sec;
    int file = open(backFile, O_RDONLY);
    if (file >= 0)
    {
        ssize_t length = read(file, said, sizeof(said) - 1);
        close(file);
        if (length > 0 && said[0] >= '0' && said[0] <= '9')
        {
            age = (long long)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000000ULL) - strtoll(said, NULL, 10);
            if (age < 0) return NO;
        }
    }
    if (age > 120) return NO;
    return info.st_ino != backReleased;
}

static id application(void) { return ((id (*)(id, SEL))objc_msgSend)((id)objc_getClass("NSApplication"), sel_registerName("sharedApplication")); }

static void hideSoon(void)
{
    static BOOL asked;
    if (asked) return;
    asked = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        asked = NO;
        id app = application();
        if (staysBack() && !((BOOL (*)(id, SEL))objc_msgSend)(app, sel_registerName("isHidden")))
            ((void (*)(id, SEL, id))objc_msgSend)(app, sel_registerName("hide:"), nil);
    });
}

static unsigned long outOfSpaces(unsigned long spaces) { return (spaces & ~(4UL | 16 | 32)) | 8 | 64; }

static void keepBack(id window)
{
    if (!window || objc_getAssociatedObject(window, &wantedAlpha)) return;
    double alpha = ((double (*)(id, SEL))objc_msgSend)(window, sel_registerName("alphaValue"));
    BOOL ignores = ((BOOL (*)(id, SEL))objc_msgSend)(window, sel_registerName("ignoresMouseEvents"));
    objc_setAssociatedObject(window, &wantedAlpha, @(alpha), OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(window, &wantedIgnores, @(ignores), OBJC_ASSOCIATION_RETAIN);
    setAlpha(window, sel_registerName("setAlphaValue:"), 0);
    setIgnoresMouse(window, sel_registerName("setIgnoresMouseEvents:"), YES);
    // A window nobody can see still gets a place in Mission Control, an empty one named Steam. A transient window
    // gets none, and Command-` passes it by: 4, 16 and 32 are the ways of taking part that it gives up for 8 and 64.
    unsigned long spaces = ((unsigned long (*)(id, SEL))objc_msgSend)(window, sel_registerName("collectionBehavior"));
    objc_setAssociatedObject(window, &wantedSpaces, @(spaces), OBJC_ASSOCIATION_RETAIN);
    setSpaces(window, sel_registerName("setCollectionBehavior:"), outOfSpaces(spaces));
    if (!anyKeptBack) fprintf(stderr, "port: Steam's windows are kept out of sight while a game starts\n");
    anyKeptBack = YES;
    hideSoon();
}

static void bringBack(void)
{
    if (!anyKeptBack) return;
    anyKeptBack = NO;
    fprintf(stderr, "port: Steam's windows are as Steam wants them again\n");
    NSArray *windows = ((id (*)(id, SEL))objc_msgSend)(application(), sel_registerName("windows"));
    for (id window in windows)
    {
        NSNumber *alpha = objc_getAssociatedObject(window, &wantedAlpha), *ignores = objc_getAssociatedObject(window, &wantedIgnores);
        if (!alpha) continue;
        objc_setAssociatedObject(window, &wantedAlpha, nil, OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(window, &wantedIgnores, nil, OBJC_ASSOCIATION_RETAIN);
        setAlpha(window, sel_registerName("setAlphaValue:"), isUpdater(window) ? 0 : alpha.doubleValue);
        setIgnoresMouse(window, sel_registerName("setIgnoresMouseEvents:"), ignores.boolValue);
        NSNumber *spaces = objc_getAssociatedObject(window, &wantedSpaces);
        if (spaces) setSpaces(window, sel_registerName("setCollectionBehavior:"), spaces.unsignedLongValue);
        objc_setAssociatedObject(window, &wantedSpaces, nil, OBJC_ASSOCIATION_RETAIN);
    }
}

// What Steam asks for while its window is kept back is noted, and given to it once it no longer is.
static void setAlphaUnlessBack(id window, SEL name, double alpha)
{
    if (objc_getAssociatedObject(window, &wantedAlpha)) { objc_setAssociatedObject(window, &wantedAlpha, @(alpha), OBJC_ASSOCIATION_RETAIN); alpha = 0; }
    setAlpha(window, name, isUpdater(window) ? 0 : alpha);
}
// Wine works a window's part in Mission Control out afresh whenever the window's state changes.
static void setSpacesUnlessBack(id window, SEL name, unsigned long spaces)
{
    if (objc_getAssociatedObject(window, &wantedSpaces)) { objc_setAssociatedObject(window, &wantedSpaces, @(spaces), OBJC_ASSOCIATION_RETAIN); spaces = outOfSpaces(spaces); }
    setSpaces(window, name, spaces);
}
static void setIgnoresUnlessBack(id window, SEL name, BOOL ignores)
{
    if (objc_getAssociatedObject(window, &wantedIgnores)) { objc_setAssociatedObject(window, &wantedIgnores, @(ignores), OBJC_ASSOCIATION_RETAIN); ignores = YES; }
    setIgnoresMouse(window, name, ignores);
}
static void orderWindowBack(id window, SEL name, long place, long other)
{
    if (place != 0 && staysBack()) keepBack(window);   // 0 is NSWindowOut
    orderWindow(window, name, place, other);
}
static void orderFrontBack(id window, SEL name, id sender)
{
    if (staysBack()) keepBack(window);
    orderFront(window, name, sender);
}
static void addChildBack(id window, SEL name, id child, long place)
{
    if (staysBack()) keepBack(child);
    addChild(window, name, child, place);
}
static void unhideUnlessBack(id app, SEL name, id sender) { if (!staysBack()) unhide(app, name, sender); }
static void activateUnlessBack(id app, SEL name, BOOL ignoring) { if (!staysBack()) activateIgnoring(app, name, ignoring); }
static void activateNowUnlessBack(id app, SEL name) { if (!staysBack()) activateNow(app, name); }
static void tryToActivateUnlessBack(id controller, SEL name, BOOL ignoring) { if (!staysBack()) tryToActivate(controller, name, ignoring); }
// The file there is ignored from then on: when Port asks for Steam's windows back, in case it couldn't take the file
// away first, and when Steam's Dock icon is clicked. A new file, which Port writes for the next game, counts again.
static void release(void)
{
    struct stat info;
    if (!stat(backFile, &info)) backReleased = info.st_ino;
    bringBack();
}
// A click on Steam's Dock icon means the person wants Steam, and Port is told so, to stop keeping it back.
static BOOL reopenReleasing(id controller, SEL name, id app, BOOL visible)
{
    release();
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:@"PortSteamOpened" object:nil userInfo:nil deliverImmediately:YES];
    return reopen(controller, name, app, visible);
}
// Someone who swipes away from a game that has just gone full screen can get Steam in front: macOS picks the program
// used last in the space it goes to, out of sight or not. The strip beside the notch is then black for as long as
// Steam is in front. So Steam hands over to the program whose window is on top there. Without one it does nothing:
// any other program could take the person to another space.
// Spaces may still be sliding, so a window counts only once its middle is on a display, and a game's never does: that
// would take the person back to it.
static void stepAside(int tries)
{
    id app = application();
    if (!staysBack() || !((BOOL (*)(id, SEL))objc_msgSend)(app, sel_registerName("isActive"))) return;
    CFArrayRef (*list)(uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCopyWindowInfo");
    int32_t (*displays)(CGPoint, uint32_t, uint32_t *, uint32_t *) = dlsym(RTLD_DEFAULT, "CGGetDisplaysWithPoint");
    bool (*readRect)(CFDictionaryRef, CGRect *) = dlsym(RTLD_DEFAULT, "CGRectMakeWithDictionaryRepresentation");
    Class running = objc_getClass("NSRunningApplication");
    if (!list || !displays || !readRect || !running) return;
    NSArray *windows = [(NSArray *)list(1 | 16, 0) autorelease];   // on screen, without the desktop's own
    for (NSDictionary *window in windows)
    {
        int owner = [window[@"kCGWindowOwnerPID"] intValue];
        if ([window[@"kCGWindowLayer"] intValue] != 0 || [window[@"kCGWindowAlpha"] doubleValue] <= 0 || owner == getpid()) continue;
        CGRect frame = {{0, 0}, {0, 0}};   // CGRectZero would need CoreGraphics linked
        uint32_t display, count = 0;
        if (!window[@"kCGWindowBounds"] || !readRect((CFDictionaryRef)window[@"kCGWindowBounds"], &frame)) continue;
        CGPoint middle = { frame.origin.x + frame.size.width / 2, frame.origin.y + frame.size.height / 2 };
        if (displays(middle, 1, &display, &count) || !count) continue;
        id other = ((id (*)(id, SEL, int))objc_msgSend)((id)running, sel_registerName("runningApplicationWithProcessIdentifier:"), owner);
        if (!other || ((long (*)(id, SEL))objc_msgSend)(other, sel_registerName("activationPolicy")) != 0) continue;
        NSString *kind = ((id (*)(id, SEL))objc_msgSend)(other, sel_registerName("bundleIdentifier"));
        if ([kind hasPrefix:@"sh.cmf.port."]) continue;   // Port itself has nothing after "port"
        SEL yield = sel_registerName("yieldActivationToApplication:");
        if ([app respondsToSelector:yield]) ((void (*)(id, SEL, id))objc_msgSend)(app, yield, other);
        ((BOOL (*)(id, SEL, unsigned long))objc_msgSend)(other, sel_registerName("activateWithOptions:"), 0);
        return;
    }
    if (tries > 1) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ stepAside(tries - 1); });
}
static BOOL policyUnlessBack(id app, SEL name, long policy) { return setPolicy(app, name, policy == 0 && staysBack() ? 1 : policy); }

static void *replace(Class class, const char *name, void *with)
{
    Method method = class_getInstanceMethod(class, sel_registerName(name));
    return method ? (void *)method_setImplementation(method, (IMP)with) : NULL;
}

static void hide(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info)
{
    Class window = objc_getClass("NSWindow"), app = objc_getClass("NSApplication");
    if (!window || !app || setAlpha) return;
    if (!getenv("PORT_HIDE_WINDOWS"))
    {
        setAlpha = replace(window, "setAlphaValue:", setAlphaUnlessBack);
        setIgnoresMouse = replace(window, "setIgnoresMouseEvents:", setIgnoresUnlessBack);
        setSpaces = replace(window, "setCollectionBehavior:", setSpacesUnlessBack);
        if (steam) setTitle = replace(window, "setTitle:", noticeUpdater);
        if (!backFile) return;
        orderWindow = replace(window, "orderWindow:relativeTo:", orderWindowBack);
        orderFront = replace(window, "orderFront:", orderFrontBack);
        addChild = replace(window, "addChildWindow:ordered:", addChildBack);
        unhide = replace(app, "unhide:", unhideUnlessBack);
        activateIgnoring = replace(app, "activateIgnoringOtherApps:", activateUnlessBack);
        activateNow = replace(app, "activate", activateNowUnlessBack);
        setPolicy = replace(app, "setActivationPolicy:", policyUnlessBack);
        Class controller = objc_getClass("WineApplicationController");   // it also asks the game to step aside
        if (controller) tryToActivate = replace(controller, "tryToActivateIgnoringOtherApps:", tryToActivateUnlessBack);
        if (controller) reopen = replace(controller, "applicationShouldHandleReopen:hasVisibleWindows:", reopenReleasing);
        [[NSDistributedNotificationCenter defaultCenter] addObserverForName:@"PortShowSteam" object:nil queue:[NSOperationQueue mainQueue]
                                                                 usingBlock:^(NSNotification *note) { release(); }];
        // At once, so that the strip is hardly seen. In the Dock it waits a moment, since a click on Steam's icon there
        // makes it active before it says so.
        [[NSNotificationCenter defaultCenter] addObserverForName:@"NSApplicationDidBecomeActiveNotification" object:nil queue:nil
                                                      usingBlock:^(NSNotification *note) {
            BOOL inDock = ((long (*)(id, SEL))objc_msgSend)(application(), sel_registerName("activationPolicy")) == 0;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, inDock ? 200 * NSEC_PER_MSEC : 0), dispatch_get_main_queue(), ^{ stepAside(10); });
        }];
        // Only while a window is kept back: once the file goes, the windows are given back.
        [[NSRunLoop mainRunLoop] addTimer:[NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
            if (anyKeptBack && !staysBack()) bringBack();
        }] forMode:NSRunLoopCommonModes];
        return;
    }
    setAlpha = replace(window, "setAlphaValue:", alwaysClear);
    setIgnoresMouse = replace(window, "setIgnoresMouseEvents:", alwaysIgnores);
    create = replace(window, "initWithContentRect:styleMask:backing:defer:", createHidden);
    setPolicy = replace(app, "setActivationPolicy:", staysOutOfDock);
    replace(app, "activateIgnoringOtherApps:", staysBehind);
}

__attribute__((constructor)) static void start(void)
{
    steam = isSteam();
    if (!getenv("PORT_HIDE_WINDOWS") && (steam || isSteamWindows())) backFile = getenv("PORT_STEAM_BACK_FILE");
    if (getenv("PORT_HIDE_WINDOWS") || steam || backFile)
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), &create, hide, CFSTR("NSApplicationWillFinishLaunchingNotification"),
                                        NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}
